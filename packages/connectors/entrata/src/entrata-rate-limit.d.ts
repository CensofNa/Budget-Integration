export interface EntrataRateLimitOptions {
    key: string;
    minDelayMs: number;
}
/**
 * Sets a shared cooldown window for a rate-limit key (for example when any
 * concurrent worker receives HTTP 429 from Entrata). All workers sharing the
 * same key will pause before starting new requests until the cooldown expires.
 */
export declare function setEntrataRateLimitCooldown(key: string, delayMs: number): void;
/**
 * Acquires the next staggered request-start slot for a rate-limit key.
 * Enforces `minDelayMs` spacing between consecutive request starts AND honors
 * any shared 429 cooldown window, without holding the lock across the full
 * HTTP response round-trip (allowing bounded in-flight concurrency).
 */
export declare function waitForEntrataRateLimitSlot(options: EntrataRateLimitOptions): Promise<void>;
/**
 * Legacy exclusive rate-limit wrapper (serializes the entire action execution).
 * Retained for backwards compatibility.
 */
export declare function runWithEntrataRateLimit<T>(options: EntrataRateLimitOptions, action: () => Promise<T>): Promise<T>;
//# sourceMappingURL=entrata-rate-limit.d.ts.map