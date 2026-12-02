export interface RateLimitDecision {
  allowed: boolean;
  retryAfterSeconds: number;
}

interface WindowEntry {
  count: number;
  expiresAt: number;
}

/**
 * Per-authenticated-account, process-local fixed-window limiter.
 *
 * This is defense in depth for a single API process. Production deployments
 * with multiple instances must also enforce shared limits at their trusted
 * API gateway or reverse proxy.
 */
export class AuthenticatedRequestRateLimiter {
  private readonly windows = new Map<string, WindowEntry>();

  constructor(
    private readonly maxRequests = 600,
    private readonly windowMs = 60_000,
    private readonly maxTrackedSubjects = 20_000,
  ) {
    if (!Number.isInteger(maxRequests) || maxRequests < 1) {
      throw new RangeError("maxRequests must be a positive integer");
    }
    if (!Number.isInteger(windowMs) || windowMs < 1) {
      throw new RangeError("windowMs must be a positive integer");
    }
    if (!Number.isInteger(maxTrackedSubjects) || maxTrackedSubjects < 1) {
      throw new RangeError("maxTrackedSubjects must be a positive integer");
    }
  }

  consume(subject: string, now = Date.now()): RateLimitDecision {
    const key = subject.trim();
    if (!key) throw new TypeError("An authenticated subject is required");

    const current = this.windows.get(key);
    if (!current || current.expiresAt <= now) {
      this.ensureCapacity(now);
      this.windows.set(key, { count: 1, expiresAt: now + this.windowMs });
      return { allowed: true, retryAfterSeconds: 0 };
    }

    if (current.count >= this.maxRequests) {
      return {
        allowed: false,
        retryAfterSeconds: Math.max(1, Math.ceil((current.expiresAt - now) / 1000)),
      };
    }

    current.count += 1;
    return { allowed: true, retryAfterSeconds: 0 };
  }

  private ensureCapacity(now: number): void {
    if (this.windows.size < this.maxTrackedSubjects) return;

    for (const [subject, entry] of this.windows) {
      if (entry.expiresAt <= now) this.windows.delete(subject);
    }

    // Bound memory even if a large number of distinct subjects arrive inside
    // one window. Evict the oldest tracked entry; upstream shared limits are
    // still required for production multi-instance protection.
    if (this.windows.size >= this.maxTrackedSubjects) {
      const oldest = this.windows.keys().next().value as string | undefined;
      if (oldest !== undefined) this.windows.delete(oldest);
    }
  }
}
