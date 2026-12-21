# PULSE Android push notifications

PULSE uses Firebase Cloud Messaging (FCM) for native Android notifications. Supabase stores per-user device tokens and the `send-push` Edge Function sends a generic notification when a chat message is created.

## 1. Register the Android app in Firebase

1. Open the Firebase console and create a Firebase project (or choose an existing project).
2. Add an Android app with the exact package name: `kz.pulse.school`.
3. Download `google-services.json`.
4. Put the file at `android/app/google-services.json` in this repository. The file contains Firebase app identifiers, not a service-account private key.

The Android build applies the Google Services Gradle plugin only when this file exists. Without it, the APK can compile but FCM token registration is intentionally skipped.

## 2. Configure the server-side FCM credential

1. In Firebase Console, open Project settings → Service accounts.
2. Generate a private key for the Firebase Admin SDK.
3. In Supabase Dashboard, open Project Settings → Edge Functions → Secrets.
4. Add a secret named `FCM_SERVICE_ACCOUNT_JSON` and set its value to the complete service-account JSON document.

**Do not put the service-account JSON or its private key in GitHub, the Android app, or the public website. Do not send it in chat.** It must stay in Supabase Edge Function secrets.

The function uses Supabase's server-side `SUPABASE_SERVICE_ROLE_KEY` environment variable and the Firebase secret above. The service-role key must never be added to frontend code.

## 3. Deploy and test

- The `send-push` Supabase Edge Function is deployed with JWT verification enabled.
- The `push_tokens` table stores Android registration tokens under row-level security; each account can manage only its own tokens.
- After a user signs in on the Android app, the native FCM token is saved to that user's profile token table.
- After a chat message is sent, PULSE invokes `send-push`; the sender is excluded from recipients.
- Android 13+ users must allow notifications when prompted.

Notifications intentionally show only the chat name and “Новое сообщение в школьном чате”, not the full message text, so private message contents are not exposed on a locked screen.
