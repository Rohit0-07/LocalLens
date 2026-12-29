# LocalLens Android device feedback

Status: Open. Reported during on-device testing. Implementation is pending owner approval.

Each entry gets its own implementation ticket when work starts. P1 covers broken
flows and correctness, P2 covers interaction and performance, and P3 covers
broader UX improvements.

| ID | Priority | Finding | Expected behavior and acceptance check |
| --- | --- | --- | --- |
| [AND-01](bugs%20solved/android-email-keyboard.md) | P1 | Email OTP opens the numeric keyboard | Closed after automated verification. Switching modes while focused starts a new keyboard session with the correct type. |
| [AND-02](bugs%20solved/home-scroll-header.md) | P2 | Home scrolling stutters and the header is bulky | Merged. The compact header follows the scroll and returns on a short reverse swipe. Frame timing on a physical phone is unverified. |
| [AND-03](android-tab-back.md) | P1 | Android Back exits from Map or Reels | Track tab visits locally and restore recent pages and their state. Home → Profile → Map → Reels should backtrack Reels → Map → Profile → Home, with Back exiting only at Home. Verify Back creates no server requests solely to restore navigation history. |
| AND-04 | P2 | Reels engagement actions are hard to see | Make Like and Comment clearly visible and easy to tap over media. Remove the on-screen reel counter while keeping both actions available. Check contrast and touch targets on light and dark media. |
| AND-05 | P1 | Like toggles feel slow and hit rate limits | Reflect the tap locally immediately, combine rapid taps into the latest intended state, and sync that state to the backend. Respect throttling and reconcile failures without drifting counts. Verify rapid taps, offline retry, and the final persisted state. |
| AND-06 | P1 | Comments show the anonymous key despite the Display Name setting | Show the comment author's display name when they selected Display Name and their anonymous key when they chose anonymous display. Verify both modes with separate author and viewer accounts, including any existing anonymity protections. |
| AND-07 | P1 | Authority resolution proof displays a file path | Community resolution verification should render the authority's proof photo from its stored media reference. Check the normal image, a missing image, and a failed load. This is separate from the existing proof-voting findings. |
| AND-08 | P2 | App screens and revisits feel slow | Profile startup and common screen revisits, then cache reusable data and media locally where it reduces latency. Bound cache size and freshness, preserve account isolation, and compare loading time and request volume before and after. |
| AND-09 | P1 | Pull-to-refresh and nearby-ward results need clarification | Refresh the current feed and verify that refreshed results and subsequent pages use the intended ward scope. Reproduce the nearby-ward behavior before implementation and confirm whether nearby wards are expected or whether refresh should always preserve the selected scope. Related to [the earlier feed refresh fix](bugs%20solved/feed-scope-all-wards.md) and [the delayed location finding](review-bugs-2026-12-22.md#10--my-ward-can-show-the-fallback-location-while-gps-is-loading). |
| AND-10 | P2 | Feed and Reels load ahead too little | Prefetch roughly 2–3 upcoming items and covers for the next 5–6 reels. Where the media format supports it, buffer a small initial portion and fetch the rest when the item is viewed. Bound concurrent work, deduplicate requests, and cancel stale work. Measure request volume and next-item readiness during rapid swipes. Related to [feed pagination](bugs%20solved/bm2-feed-keyset-cursor.md). |
| AND-11 | P1 | Local OTP defaults to `000000` | Generate a fresh OTP for local development, make it visible in the backend's local development log, and send no SMS. Verify that the generated code works and that OTP values stay out of API responses and production logs. |
| AND-12 | P1 | Flagging needs per-profile deduplication and visible details | Keep the post's three-dot menu as the flag entry point. Enforce one flag per profile per post, including retries and concurrent attempts. Show viewers a flag indicator and count, with reasons available when they tap it. Review which reasons are public with the owner before changing visibility. |
| AND-13 | P3 | General UI and UX polish | Review the primary on-device flows for usability, spacing, hierarchy, and control placement. Agree on the specific screens and changes before implementation. |
| AND-14 | P1 | Repeated location requests and false location-services prompt | Identify which screens and lifecycle events trigger repeated location reads. Reuse a suitable fix and stop polling when the active feature no longer needs it. Show “switch on location services” only when the OS reports services disabled. Check enabled services with a pending or slow GPS fix, denied permission, timeouts, and screen transitions on Android. Related to [Bug 10](review-bugs-2026-12-22.md#10--my-ward-can-show-the-fallback-location-while-gps-is-loading), which covers feed behavior while a location request is pending. |
| AND-15 | P2 | Issue-card metadata overflows at narrow widths in widget tests | Check `issueHeaderMeta` on a 320 logical-pixel viewport with an older road issue. The Flutter test font produced a 72-pixel horizontal overflow. Confirm with the device font and keep the category, ward and timestamp readable. |

AND-08 covers general local caching. AND-10 covers bounded feed and reel prefetch.
AND-03 stores navigation history on the device.
