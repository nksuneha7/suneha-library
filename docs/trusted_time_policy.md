# Trusted UTC time policy

Security-sensitive subscription and student-fee decisions use one runtime
clock. The app writes a server timestamp to
`users/{uid}/internal/trusted_time`, reads it back from the Firestore server,
and advances it with `Stopwatch.elapsed`. Android wall-clock and timezone
changes are never inputs to this clock.

The runtime verification is scoped to the authenticated UID and is fresh for
at most 24 hours. It is refreshed after login, app launch, app resume, when a
previously unavailable network is detected by the retry loop, and before
time-sensitive writes when no fresh clock is available. Concurrent refreshes
share one request.

After a fresh offline restart there is no secure absolute time. Existing
Firestore data remains readable, but the app does not create pending-fee
state, advance fee cycles, or allow subscription-protected writes. The user is
shown: “Internet connection is required to verify subscription time.”
Temporary verification failure is represented as unverified/read-only, not as
an expired subscription.

Firestore Security Rules remain the final authority. Subscription expiry,
trial creation limits, due-state transitions, due-date advancement, and
billing-processing timestamps are checked against `request.time`.
