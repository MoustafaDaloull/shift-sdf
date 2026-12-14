<?php

declare(strict_types=1);

namespace App\Shared\Exceptions;

use App\Shared\Http\ApiResponse;
use App\Shared\Support\TraceContext;
use Illuminate\Auth\Access\AuthorizationException as LaravelAuthorizationException;
use Illuminate\Auth\AuthenticationException;
use Illuminate\Database\RecordNotFoundException;
use Illuminate\Database\RecordsNotFoundException;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Auth;
use Illuminate\Support\Facades\Log;
use Illuminate\Validation\ValidationException as LaravelValidationException;
use Symfony\Component\HttpKernel\Exception\AccessDeniedHttpException;
use Symfony\Component\HttpKernel\Exception\HttpExceptionInterface;
use Symfony\Component\HttpKernel\Exception\MethodNotAllowedHttpException;
use Symfony\Component\HttpKernel\Exception\NotFoundHttpException;
use Symfony\Component\HttpKernel\Exception\TooManyRequestsHttpException;
use Throwable;

/**
 * يحوّل أي استثناء إلى استجابة `ECS-003` — النقطة الوحيدة التي تُبنى فيها
 * حمولة الخطأ في المنصة.
 *
 * ── لماذا واحدة لا واحدة لكل موديول ─────────────────────────────────────
 * `ECS-003` و`ECS-009` و`ECS-010` قيود على **كل** استجابة خطأ. وقيدٌ يُعاد
 * تنفيذه في عشرين موضعًا يُنفَّذ في تسعة عشر ويُنسى في واحد — ولا يظهر
 * النسيان في المُهمِل بل عند المستهلك، بعد النشر. فالتحويل هنا وحده،
 * والموديول لا يملك إلا أن يرمي استثناءً.
 *
 * ── ما يعبر كما هو وما يُبدَّل ──────────────────────────────────────────
 * `DomainException` تعبر بكودها وفئتها وحالتها. وكل ما عداها يُطبَّع إلى
 * أقرب كود معتمد في `ECS-007` — لا يُخترع كود، ولا يُترك استثناء بلا شكل.
 *
 * ── التسجيل في `bootstrap/app.php` ──────────────────────────────────────
 *   $exceptions->shouldRenderJsonWhen(ApiSurface::matches(...));
 *   $exceptions->render(function (Throwable $e, Request $request) {
 *       if (! ApiSurface::matches($request)) { return null; }
 *       return app(ApiExceptionRenderer::class)->render($request, $e);
 *   });
 *
 * ── ما يصل إلى هنا ليس الاستثناء الأصلي دائمًا ──────────────────────────
 * `Handler::render` يمرّر الاستثناء على `prepareException` **قبل** نداءات
 * التصيير: `AuthorizationException` الإطار تصير `AccessDeniedHttpException`
 * (أو `HttpException` بحالتها إن حُدّدت، `404` مع `denyAsNotFound`)،
 * و`ModelNotFoundException` تصير `NotFoundHttpException`، و`TokenMismatch`
 * تصير `HttpException(419)` — والأصل في `getPrevious()`. فالتصنيف أدناه يقرأ
 * الحالة والسابق معًا، لا الصنف الأصلي وحده.
 *
 * @see docs/03-development/error-contract-standard.md
 */
final class ApiExceptionRenderer
{
    public function __construct(private readonly TraceContext $trace) {}

    public function render(Request $request, Throwable $e): JsonResponse
    {
        $domain = $this->normalise($e);

        $this->record($request, $domain, $e);

        $response = $this->respond($domain);
        $response->headers->add($domain->responseHeaders() + $this->rateLimitHeaders($e));

        return $response;
    }

    /**
     * ترويسات `429` من محدِّد الإطار (`Retry-After` · `X-RateLimit-*`) تعبر
     * إلى الاستجابة — المغلّف يُبنى من جديد، فلولا هذا لضاعت، وهي ما يقول
     * للعميل متى يعيد المحاولة (`API-025`).
     *
     * @return array<string, string>
     */
    private function rateLimitHeaders(Throwable $e): array
    {
        if (! $e instanceof HttpExceptionInterface || $e->getStatusCode() !== 429) {
            return [];
        }

        $carried = [];

        foreach ($e->getHeaders() as $name => $value) {
            if (strcasecmp((string) $name, 'Retry-After') === 0 || stripos((string) $name, 'X-RateLimit-') === 0) {
                $carried[(string) $name] = is_array($value) ? implode(', ', $value) : (string) $value;
            }
        }

        return $carried;
    }

    /**
     * يُرجع كل استثناء إلى الهرم المعتمد.
     */
    private function normalise(Throwable $e): DomainException
    {
        return match (true) {
            $e instanceof DomainException => $e,
            $e instanceof LaravelValidationException => $this->fromLaravelValidation($e),
            $e instanceof AuthenticationException => AuthorizationException::unauthenticated(),
            // Normally already converted by `prepareException` (see the class
            // header) and handled in `fromHttpException`; kept for a direct call.
            $e instanceof LaravelAuthorizationException => $e->status() === 404
                ? ValidationException::notFound()
                : AuthorizationException::forbidden(),
            $e instanceof RecordsNotFoundException,
            $e instanceof RecordNotFoundException => ValidationException::notFound(),
            $e instanceof HttpExceptionInterface => $this->fromHttpException($e),
            default => SystemException::unexpected($e->getMessage()),
        };
    }

    /**
     * أخطاء التحقق مجمَّعة — `ECS-015` — وكلٌّ مربوط بحقله — `ECS-016`.
     *
     * الحالة `422` من افتراض الفئة (`ECS-008`) — وهي حالة الإطار نفسها،
     * فلا يفرّق عميل الواجهة بين تحقق `FormRequest` وتحقق يرميه الموديول.
     * `400` تبقى للطلب المشوَّه الذي لا يُفهم أصلًا (انظر `fromHttpException`).
     */
    private function fromLaravelValidation(LaravelValidationException $e): ValidationException
    {
        $details = [];

        foreach ($e->errors() as $field => $messages) {
            foreach ($messages as $message) {
                $details[] = new ErrorDetail(
                    code: 'ERR-SYS-VAL-002',
                    message: $message,
                    field: $field,
                );
            }
        }

        return ValidationException::invalidFormat(
            'يُرجى تصحيح البيانات المُدخلة.',
            $details,
        );
    }

    /**
     * استثناءات الإطار التي لا نقطةَ عقدٍ لها — مسار غير موجود · سجلّ غير
     * موجود · رفض صلاحية · تجاوز حدّ · طلب مشوَّه.
     *
     * `ERR-SYS-VAL-005` (`404`) لسجلٍّ غير موجود — ربط النموذج و`findOrFail`
     * (`ModelNotFoundException` ⟵ `NotFoundHttpException`) و`denyAsNotFound`
     * في سياسة — بجسمٍ واحد للحالتين (`ECS-011`): لا يُعرف منه إن كان السجل
     * غائبًا أو خارج النطاق.
     *
     * `ERR-SYS-VAL-004` لطلبٍ إلى مسارٍ غير موجود أو بطريقة HTTP غير مدعومة —
     * خطأُ طالبٍ لا خطأُ نظام، فيُصنَّف `VALIDATION` (يُسجَّل تحذيرًا بلا أثر
     * مكدّس، ورسالتُه تصل العميل) **مع الإبقاء على حالة HTTP الحقيقية**
     * `404`/`405`.
     *
     * رفضُ `authorize()`/`Gate` يصل هنا `AccessDeniedHttpException` (انظر رأس
     * الصنف)، فيُجاب `ERR-SYS-AUZ-002` بحالة `403` — لا `ERR-SYS-SYS-001`
     * وتسجيلَ عطب.
     *
     * وتجاوزُ الحدّ: محدِّدٌ بلا ردٍّ خاص يرمي `ThrottleRequestsException` — وهي
     * `TooManyRequestsHttpException` — فتُجاب `ERR-SYS-BIZ-001` بحالة `429`
     * ورسالةٍ صريحة وتسجيلِ تحذير، وترويسةُ `Retry-After` تعبر معها.
     *
     * وبقية `4xx` (`400` طلب مشوَّه · `413` جسم أكبر من المسموح · `419` رمز
     * CSRF منتهٍ) أخطاءُ طالب: تُصنَّف `VAL`/`AUZ` بحالتها الحقيقية وتُسجَّل
     * تحذيرًا. ولا يبقى على `ERR-SYS-SYS-001` إلا `5xx`.
     */
    private function fromHttpException(HttpExceptionInterface $e): DomainException
    {
        $status = $e->getStatusCode();
        $previous = $e->getPrevious();

        if ($status === 404 && (
            $previous instanceof RecordsNotFoundException
            || $previous instanceof RecordNotFoundException
            || $previous instanceof LaravelAuthorizationException
        )) {
            return ValidationException::notFound();
        }

        if ($e instanceof NotFoundHttpException || $e instanceof MethodNotAllowedHttpException) {
            return new ValidationException(
                'ERR-SYS-VAL-004',
                'المسار غير موجود أو طريقة الطلب غير مدعومة.',
                [],
                $status,
            );
        }

        if ($e instanceof AccessDeniedHttpException || $previous instanceof LaravelAuthorizationException || $status === 403) {
            return AuthorizationException::forbidden();
        }

        if ($e instanceof TooManyRequestsHttpException || $status === 429) {
            return BusinessRuleException::rateLimitExceeded();
        }

        return match (true) {
            $status === 401 => AuthorizationException::unauthenticated(),
            $status === 419 => new AuthorizationException(
                'ERR-SYS-AUZ-003',
                'انتهت صلاحية الجلسة أو النموذج. يُرجى تحديث الصفحة والمحاولة من جديد.',
                [],
                419,
            ),
            $status === 413 => new ValidationException(
                'ERR-SYS-VAL-003',
                'حجم الطلب أكبر من المسموح.',
                [],
                413,
            ),
            $status >= 400 && $status < 500 => new ValidationException(
                'ERR-SYS-VAL-002',
                'تعذّرت قراءة الطلب. يُرجى التحقق من صيغته.',
                [],
                $status,
            ),
            default => new SystemException(
                'ERR-SYS-SYS-001',
                $e->getMessage(),
                [],
                $status,
            ),
        };
    }

    /**
     * البناء يمرّ بـ`ApiResponse` لا بـ`response()->json()` مباشرة — `CS-016`.
     * موضع واحد يبني المغلّف، وموضع واحد (هذا) يقرر ما يدخله.
     */
    private function respond(DomainException $domain): JsonResponse
    {
        $category = $domain->category();

        return ApiResponse::error(
            code: $domain->errorCode(),
            type: $category->value,
            // `ECS-010`: رسالة أخطاء النظام تُستبدل دائمًا، لأنها مُشتقّة من
            // استثناء داخلي فتحمل ما يمنعه `ECS-009`. الأصل ذهب إلى السجل.
            message: $category->exposesItsMessage()
                ? $domain->getMessage()
                : SystemException::GENERIC_MESSAGE,
            traceId: $this->trace->id(),
            status: $domain->httpStatus(),
            details: array_map(
                static fn (ErrorDetail $detail): array => $detail->toArray(),
                $domain->details(),
            ),
        );
    }

    /**
     * السجل الداخلي — `ECS-021`.
     *
     * هنا يذهب ما مُنع من الاستجابة: نص الاستثناء الأصلي وأثر المكدّس وسياق
     * المزوّد. والرابط بين الاثنين هو `trace_id` وحده.
     */
    private function record(Request $request, DomainException $domain, Throwable $original): void
    {
        $category = $domain->category();
        $isSevere = in_array($category, [ErrorCategory::System, ErrorCategory::Integration], true);

        $context = [
            'trace_id' => $this->trace->id(),
            'error_code' => $domain->errorCode(),
            'error_type' => $category->value,
            'module' => $this->moduleOf($domain->errorCode()),
            'endpoint' => $request->getMethod().' '.$request->path(),
            'actor_id' => $this->actorId(),
            'request_summary' => $this->summarise($request),
            'severity' => $isSevere ? 'ERROR' : 'WARNING',
        ];

        // `stack_trace` إلزامي لأخطاء النظام وحدها (`ECS-021`) — ولها تحديدًا
        // لأن رسالتها لا تصل المستخدم، فلو لم يُسجَّل الأثر لضاع العطب كله.
        if ($category === ErrorCategory::System) {
            $context['exception'] = $original::class.': '.$original->getMessage();
            $context['stack_trace'] = $original->getTraceAsString();
        }

        $context += $domain->logContext();

        $isSevere
            ? Log::error($domain->getMessage(), $context)
            : Log::warning($domain->getMessage(), $context);
    }

    /**
     * كود الموديول من كود الخطأ — `ERR-XXX-VAL-001` ⟵ `XXX`.
     */
    private function moduleOf(string $errorCode): string
    {
        return explode('-', $errorCode)[1] ?? 'SYS';
    }

    /**
     * `actor_id` «إلزامي عند التوفر» (`ECS-021`).
     *
     * `hasUser()` تقرأ ما استقرّ في الحارس ولا تستدعي المزوّد، فلا يحاول
     * المُصيِّر مصادقةَ من فشل طلبه — ومُصيِّرٌ يرمي أثناء تصييره خطأً يُنتج
     * `500` فارغة بلا `trace_id`، وهي أسوأ ما ينتهي إليه هذا المسار.
     */
    private function actorId(): int|string|null
    {
        try {
            return Auth::hasUser() ? Auth::id() : null;
        } catch (Throwable) {
            return null;
        }
    }

    /**
     * ملخص الطلب «بدون بيانات حساسة» (`ECS-021`).
     *
     * تُسجَّل **أسماء** الحقول لا قيمها. والبديل — قائمة منع لأسماء حساسة —
     * يفشل مفتوحًا: أول حقل لم يخطر على بال كاتب القائمة يُسجَّل بقيمته.
     * وأسماء الحقول وحدها تكفي لإعادة بناء شكل الطلب عند التشخيص.
     *
     * @return array<string, mixed>
     */
    private function summarise(Request $request): array
    {
        return [
            'input_keys' => array_keys($request->all()),
            'ip' => $request->ip(),
        ];
    }
}
