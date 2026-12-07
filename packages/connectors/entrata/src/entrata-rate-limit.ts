const sourceLocks = new Map<string, Promise<void>>();
const slotLocks = new Map<string, Promise<void>>();
const nextAllowedAt = new Map<string, number>();
const cooldownUntil = new Map<string, number>();

function sleep(ms: number): Promise<void> {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

export interface EntrataRateLimitOptions {
  key: string;
  minDelayMs: number;
}

/**
 * Sets a shared cooldown window for a rate-limit key (for example when any
 * concurrent worker receives HTTP 429 from Entrata). All workers sharing the
 * same key will pause before starting new requests until the cooldown expires.
 */
export function setEntrataRateLimitCooldown(
  key: string,
  delayMs: number
): void {
  if (!Number.isFinite(delayMs) || delayMs <= 0) {
    return;
  }

  const target = Date.now() + delayMs;
  const existing = cooldownUntil.get(key) ?? 0;

  if (target > existing) {
    cooldownUntil.set(key, target);
  }
}

/**
 * Acquires the next staggered request-start slot for a rate-limit key.
 * Enforces `minDelayMs` spacing between consecutive request starts AND honors
 * any shared 429 cooldown window, without holding the lock across the full
 * HTTP response round-trip (allowing bounded in-flight concurrency).
 */
export async function waitForEntrataRateLimitSlot(
  options: EntrataRateLimitOptions
): Promise<void> {
  const previous = slotLocks.get(options.key) ?? Promise.resolve();

  let release!: () => void;

  const current = new Promise<void>((resolve) => {
    release = resolve;
  });

  slotLocks.set(
    options.key,
    previous.then(() => current)
  );

  await previous;

  try {
    while (true) {
      const now = Date.now();
      const minNext = nextAllowedAt.get(options.key) ?? 0;
      const coolUntil = cooldownUntil.get(options.key) ?? 0;
      const waitUntil = Math.max(minNext, coolUntil);

      if (waitUntil > now) {
        await sleep(waitUntil - now);
        // Re-check in case another in-flight worker extended cooldown while we slept.
        continue;
      }

      nextAllowedAt.set(
        options.key,
        Date.now() + Math.max(0, options.minDelayMs)
      );
      break;
    }
  } finally {
    release();

    if (slotLocks.get(options.key) === current) {
      slotLocks.delete(options.key);
    }
  }
}

/**
 * Legacy exclusive rate-limit wrapper (serializes the entire action execution).
 * Retained for backwards compatibility.
 */
export async function runWithEntrataRateLimit<T>(
  options: EntrataRateLimitOptions,
  action: () => Promise<T>
): Promise<T> {
  const previous = sourceLocks.get(options.key) ?? Promise.resolve();

  let release!: () => void;

  const current = new Promise<void>((resolve) => {
    release = resolve;
  });

  sourceLocks.set(
    options.key,
    previous.then(() => current)
  );

  await previous;

  try {
    await sleep(options.minDelayMs);
    return await action();
  } finally {
    release();

    if (sourceLocks.get(options.key) === current) {
      sourceLocks.delete(options.key);
    }
  }
}
