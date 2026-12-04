# Changes — Nov 27 review round
- ADDED lib/widgets/one_time_promo_dialog.dart (main.dart imported it but it was missing from the project files).
- Logout now clears the cache AND the "unlocked this session" flag (before, a second account on the same run could skip the PIN lock).
- Cached pages now respect their 15s / 25s limits, so server/admin changes show within 15-30 seconds.
- Transfer, Bonus Transfer and Program pages open instantly from cache. Terms/Privacy show a thin progress bar instead of a blocking spinner.
- Good News banner uses the app's theme colour.
- Receipt card is now compact (about 330 px wide, smaller header, text and spacing), like a standard bank receipt. Size only; content unchanged.

## Cache + live refresh round
- Whole app refreshes in the background every 60 seconds while it is open (balance, history, notices, prices, rewards); pausing the app stops it, resuming refreshes at once if more than 30 s passed.
- Pull-to-refresh (Home, Profile, Rewards, Support, History, Program) now refreshes EVERYTHING in the app immediately, and screens redraw by themselves.
- Live screens (Home, Notifications, Rewards, Support, Referral, Profile, History page 1) update on their own when new data arrives.
- Cache hardening: a request that finishes after logout can no longer write into the next customer's cache; the same page is never fetched twice at once; requests time out (20 s) instead of hanging; transfer/bulk SMS/airtime-to-cash caches are cleared after money moves; profile refresh no longer wipes the whole cache.
- Prices/plans are never shown older than ~25 s without asking the server; other pages open instantly and refresh in the background.

## Instant-open fix
- Every page now opens at once from saved data (WhatsApp style) and refreshes quietly in the background. Saved data is never marked "old", never deleted after purchases, and a failed request can no longer leave a page spinning forever.

## Loading-forever fix
- ROOT CAUSE: the request de-duplication waited on itself, so any page with nothing saved (first login after install, first open of a programme) never finished loading until the app was restarted. Fixed in api_service.dart.
- Pull-to-refresh waits at most 5 seconds, then shows "Updated just now" (or "No connection...") at the bottom.

## App: Continue with Google
- Login screen (Android): "Continue with Google" under Login. Uses the google_sign_in package; the server (api/v1/mobile/google-login.php) checks Google's token and signs in the EXISTING account with the same, verified email. No account is created.
- Needs Android OAuth clients in Google Cloud (package com.katsinasub.app + the SHA-1 of the signing key) - see the instructions.

## Receipt buttons + easier registration password
- Receipt: the Balance Before/After card is gone (smaller receipt); two buttons: Share (share sheet) and Download (saves the receipt straight into the phone gallery, album KATSINASUB). Uses the gal package.
- Register (website + app + app API): any 8 or more characters is accepted. The strength bar/warning stays as advice only.

## Fixed-size receipt, duplicate PIN, fingerprint cleared on logout
- Receipt: every receipt now has the SAME size and shape (656:952, like the OPay receipt) whatever was bought; thinner space around the dashed line; smaller header; the "Transaction Type" row is dropped when it only repeats the title; if a receipt has very many lines they shrink a little to fit, the receipt itself never grows. The copy icons are hidden in the saved/shared picture.
- Fingerprint: logging out (and every new sign-in) now clears the fingerprint setting from the phone; after logging in again it must be set up again.

## Round: purchase fingerprint, bell badge, receipt buttons
- Purchase fingerprint (and the PIN saved for it) is now also removed at logout / new sign-in, like the login fingerprint.
- Bell badge: the app's background refresh no longer marks notifications as read (notifications.php?peek=1); they are marked read only when the notifications screen is opened.
- Receipt: Share and Download are pinned to the bottom of the screen.
