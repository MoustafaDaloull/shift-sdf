<?php

declare(strict_types=1);

namespace App\Shared\Exceptions;

/**
 * انتهاك قاعدة عمل — `ECS-001` فئة `BUSINESS_RULE`.
 *
 * العملية سليمة الصيغة لكنها تخالف قاعدة معتمدة. غير قابل لإعادة المحاولة
 * حتى تتغير الظروف (`ECS-023`).
 *
 * الحالة الافتراضية `409` (`ECS-008`)، فيفرّق العميل بين قاعدة عمل وحقلٍ
 * مرفوض (`422`) دون قراءة الكود.
 *
 * ── «المورد غير موجود» ليس من هذه الفئة ────────────────────────────────
 * سجلٌّ غير موجود أو خارج نطاق بيانات المستخدم يُرمى له
 * `ValidationException::notFound()` — الكود العام `ERR-SYS-VAL-005` بحالة
 * `404` وجسمٍ واحد للحالتين (`ECS-007` · `ECS-011`)، كي لا يُكشف وجود سجلٍّ
 * خارج النطاق. فلا يسكّ الموديول كود `BIZ` بحالة `404` لهذا الغرض.
 */
class BusinessRuleException extends DomainException
{
    /** ثوانٍ حتى تُقبل المحاولة التالية — تُكتب في `Retry-After`. */
    private ?int $retryAfterSeconds = null;

    /**
     * `ERR-SYS-BIZ-001` — تجاوز حدّ المعدّل (`ECS-007` · `API-025`).
     *
     * مسكوك في فئة **متوقَّعة** لا في `SYS`، كي يقرأ الطالب جملة الحكم نفسها
     * بدل رسالة `ECS-010` العامة، ويسجّل المُصيِّر تحذيرًا لا عطبَ نظام.
     * `BIZ` لأن `ECS-002` يُصنِّف تجاوزَ حدٍّ هناك. والحالة `429` من `API-025`
     * وتتجاوز افتراض `ECS-008`.
     *
     * `$retryAfterSeconds` (اختياري) يخرج ترويسةَ `Retry-After` — من يعرف
     * متى ينفتح الحدّ يقوله، كي لا يعيد العميل المحاولة عشوائيًا.
     */
    public static function rateLimitExceeded(?int $retryAfterSeconds = null): self
    {
        $e = new self('ERR-SYS-BIZ-001', 'تجاوزتَ حدَّ المحاولات', httpStatus: 429);
        $e->retryAfterSeconds = $retryAfterSeconds;

        return $e;
    }

    /**
     * @return array<string, string>
     */
    public function responseHeaders(): array
    {
        return $this->retryAfterSeconds === null
            ? []
            : ['Retry-After' => (string) max(0, $this->retryAfterSeconds)];
    }

    final public function category(): ErrorCategory
    {
        return ErrorCategory::BusinessRule;
    }
}
