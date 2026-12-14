<?php

declare(strict_types=1);

namespace Tests\Feature;

use App\Shared\Exceptions\BusinessRuleException;
use Closure;
use Illuminate\Auth\Access\Response as GateResponse;
use Illuminate\Database\Eloquent\ModelNotFoundException;
use Illuminate\Foundation\Http\FormRequest;
use Illuminate\Http\Exceptions\HttpResponseException;
use Illuminate\Http\Exceptions\ThrottleRequestsException;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Gate;
use Illuminate\Support\Facades\Route;
use Tests\TestCase;

/**
 * The HTTP status of each error category, as the client reads it (ECS-008):
 * VALIDATION 422 · BUSINESS_RULE 409 · AUTHORIZATION 403 · unauthenticated 401
 * · not found / out of scope 404 `ERR-SYS-VAL-005` with one body for both.
 *
 * Each case goes through the real kernel, because the failures this guards
 * against happen BEFORE the renderer sees the exception: `prepareException`
 * turns a Gate denial into `AccessDeniedHttpException`, and the `auth`
 * middleware calls `route('login')` for a request without
 * `Accept: application/json`. A test that calls the renderer directly would
 * stay green through both.
 *
 * The probe routes exist only inside this test.
 */
final class ErrorStatusContractTest extends TestCase
{
    private const BASE = '/api/v1/__probe';

    protected function setUp(): void
    {
        parent::setUp();

        Gate::define('probe-deny', static fn ($user = null): bool => false);
        Gate::define('probe-hidden', static fn ($user = null): GateResponse => GateResponse::denyAsNotFound());

        Route::middleware('api')->prefix(ltrim(self::BASE, '/'))->group(function (): void {
            Route::post('validation', static fn (ErrorStatusProbeRequest $request) => ['ok' => true]);
            Route::get('business-rule', static function (): never {
                throw new BusinessRuleException('ERR-PRB-BIZ-001', 'قاعدة عمل مخالفة.');
            });
            Route::get('forbidden', static function (): never {
                Gate::authorize('probe-deny');

                throw new \LogicException('unreachable');
            });
            Route::get('missing', static function (): never {
                throw new ModelNotFoundException;
            });
            Route::get('hidden', static function (): never {
                Gate::authorize('probe-hidden');

                throw new \LogicException('unreachable');
            });
            Route::get('throttled', static function (): never {
                throw new ThrottleRequestsException('Too Many Attempts.', null, ['Retry-After' => 30]);
            });
            // From a MIDDLEWARE: `Route::run` already catches one thrown by
            // the action itself, so only this path reaches the renderer.
            Route::get('ready-response', static fn () => ['ok' => true])
                ->middleware(ErrorStatusProbeMiddleware::class);
            Route::get('private', static fn () => ['ok' => true])->middleware('auth:sanctum');
        });
    }

    public function test_form_request_validation_is_422(): void
    {
        $this->postJson(self::BASE.'/validation', [])
            ->assertStatus(422)
            ->assertJsonPath('success', false)
            ->assertJsonPath('error.type', 'VALIDATION')
            ->assertJsonPath('error.details.0.field', 'name');
    }

    public function test_business_rule_is_409(): void
    {
        $this->getJson(self::BASE.'/business-rule')
            ->assertStatus(409)
            ->assertJsonPath('error.code', 'ERR-PRB-BIZ-001')
            ->assertJsonPath('error.type', 'BUSINESS_RULE');
    }

    public function test_authorize_denial_is_403_not_a_system_error(): void
    {
        $this->getJson(self::BASE.'/forbidden')
            ->assertStatus(403)
            ->assertJsonPath('error.code', 'ERR-SYS-AUZ-002')
            ->assertJsonPath('error.type', 'AUTHORIZATION');
    }

    public function test_missing_and_hidden_records_share_one_404_body(): void
    {
        $missing = $this->getJson(self::BASE.'/missing')
            ->assertStatus(404)
            ->assertJsonPath('error.code', 'ERR-SYS-VAL-005');

        $hidden = $this->getJson(self::BASE.'/hidden')
            ->assertStatus(404)
            ->assertJsonPath('error.code', 'ERR-SYS-VAL-005');

        $withoutTrace = static function (array $body): array {
            unset($body['error']['trace_id']);

            return $body;
        };

        $this->assertSame($withoutTrace($missing->json()), $withoutTrace($hidden->json()));
    }

    public function test_unauthenticated_without_accept_header_is_401_json(): void
    {
        $this->get(self::BASE.'/private')
            ->assertStatus(401)
            ->assertHeader('X-Trace-Id')
            ->assertJsonPath('error.code', 'ERR-SYS-AUZ-001');
    }

    public function test_rate_limit_is_429_and_keeps_retry_after(): void
    {
        $this->getJson(self::BASE.'/throttled')
            ->assertStatus(429)
            ->assertHeader('Retry-After', '30')
            ->assertJsonPath('error.code', 'ERR-SYS-BIZ-001');
    }

    public function test_http_response_exception_keeps_its_own_response(): void
    {
        $this->getJson(self::BASE.'/ready-response')
            ->assertStatus(418)
            ->assertSee('teapot');
    }
}

/**
 * Answers with a ready response before the action runs.
 */
final class ErrorStatusProbeMiddleware
{
    public function handle(Request $request, Closure $next): never
    {
        throw new HttpResponseException(response('teapot', 418));
    }
}

/**
 * A real FormRequest, so the 422 case runs through the same path a module's
 * request class does.
 */
final class ErrorStatusProbeRequest extends FormRequest
{
    /**
     * @return array<string, list<string>>
     */
    public function rules(): array
    {
        return ['name' => ['required', 'string']];
    }
}
