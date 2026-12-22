# Connect Jugni to cloud storage

**Settings → Jugni Cloud** is the default. Bring your own Supabase project and Cloudinary account. You pay those providers directly for any usage beyond your plan. No central Jugni server or developer credentials are required. Sync starts only after you connect. Existing S3 and WebDAV users can continue under **Advanced storage**.

**Before starting**, open **Settings → Backup → Export data** on each device. Keep the JSON private and back up your music separately. Exported data is plaintext and does not contain your audio files or saved connection credentials.

## Decide what to sync

| Content | Behavior |
| --- | --- |
| Playlists, favorites, play history, settings, display edits, saved mixes, recipes and cached lyrics | Included when you sync |
| Audio files | Uploaded only for folders checked under **Upload**. Start with a small Windows folder. |
| Android folders chosen through the system picker | Check **Upload** beside the folder to mirror it. Allow temporary space for a copy of the largest song. The folder permission stays local. |
| Smart playlists and keyboard shortcuts | Smart rules sync. Keyboard shortcuts stay on each device. |
| Local folder permissions, queue, timers, undo history and connection details | Stay on the device |

Playlists contain track IDs. Windows identifies scanned audio by file contents, Android document folders use document IDs, and YouTube imports use video IDs. The same recording can have different IDs on different devices. To play Windows tracks on Android without relying on matching local IDs, enable audio upload on Windows first.

## Jugni Cloud setup

Do this once for your own library. Use the same project and login on every device. The Windows ZIP and the separate setup ZIP include the `supabase` folder. Android users can deploy it from a computer.

### 1. Create the accounts

1. Create a dedicated [Supabase project](https://supabase.com/dashboard) and save the database password privately. From the Connect panel or project settings copy the project URL (`https://PROJECT_REF.supabase.co`) and **publishable** key starting with `sb_publishable_`. Never enter a database password, secret key or service-role key in Jugni.
2. In Supabase Authentication, enable email/password sign-in and email confirmation. Configure a site URL you control for the confirmation redirect. You will return to Jugni manually. For a private project, disable new signups after confirming your account. Anyone you allow to register can consume your storage and bandwidth.
3. Create a [Cloudinary](https://cloudinary.com/) account. Use a dedicated product environment with the standard api.cloudinary.com endpoint. Get its cloud name, API key and API secret from the console. Keep authenticated raw asset delivery enabled.

### 2. Deploy the database and media function

From the directory containing `supabase/config.toml`, use the [Supabase CLI](https://supabase.com/docs/guides/local-development/cli/getting-started). Replace PROJECT_REF with the first part of your project hostname. Review the proposed migration before accepting it.

```sh
npx supabase login
npx supabase link --project-ref PROJECT_REF
npx supabase db push
```

The migration creates `public.jugni_libraries` with one versioned JSON library per signed-in user. Row-level security limits reads and writes to the owner. For a project with existing migrations, run the supplied [SQL file](supabase/migrations/202612220001_jugni.sql) once in the SQL Editor instead of pushing unrelated migrations.

In the Supabase dashboard, open **Edge Functions → Secrets**. Add these three values using [Supabase secret management](https://supabase.com/docs/guides/functions/secrets).

| Secret name | Value from your Cloudinary environment |
| --- | --- |
| `CLOUDINARY_CLOUD_NAME` | Cloud name |
| `CLOUDINARY_API_KEY` | API key |
| `CLOUDINARY_API_SECRET` | API secret |

Do not paste these values into Jugni, Git, or a mobile build. Deploy the included function with its JWT checks enabled.

```sh
npx supabase functions deploy jugni-media --project-ref PROJECT_REF
```

The function checks the user's token with Supabase Auth, uses the verified user ID as the storage namespace and sends audio and artwork to Cloudinary as [authenticated assets](https://cloudinary.com/documentation/control_access_to_media). Downloads use short-lived links inside the function. Supabase and Cloudinary can access their respective data. Jugni Cloud does not provide end-to-end encryption. Media passes through the function, so monitor both providers' quotas. Keep the function and account private.

### 3. Sign in and verify

1. In **Settings → Jugni Cloud → Create account**, enter the project URL, publishable key, email and a new password for your Jugni login. Confirm the email. If you already have a confirmed user in Supabase Auth, use **Sign in** instead.
2. Sign in and approve syncing this local library. Jugni checks the database and writes, reads and removes a small media probe before saving the connection. Access and refresh tokens use device secure storage. The password is never saved. Verify **Last sync** changes.
3. Add a small test playlist and select **Sync now**. Check for a row in `jugni_libraries`. To test music, add a small music folder, then check **Upload** for it and sync again. Check for assets under the public ID prefix `jugni/USER_UUID/`. Embedded artwork travels with the file. Available local cover files up to 8 MiB can also be stored separately.
4. On the other device, sign in to the same project and account. Sync, open the playlist, select **Make available offline**, then play with networking disabled. Test with one track before enabling more folders.
5. **Sign out** removes saved session credentials and clears upload selections. Local music, playlists and history remain, as do server copies. Use one account per local library. Switching accounts can merge local history into the new account. Existing remote audio is not copied between providers.

If sign-in fails, check the project URL, publishable key and email confirmation. For HTTP 401, sign in again. For 403 check confirmation and row policies. For 404 check the migration and function name. For 502 or 503 check the function logs, secrets and Cloudinary permissions. A revision conflict means another device saved first. Retry sync to merge its changes.

## Advanced storage — Nextcloud WebDAV

1. [Choose a Nextcloud provider](https://nextcloud.com/sign-up/) with WebDAV support or use an existing Nextcloud server. Create an account and sign in. Check its storage quota before uploading music.
2. In **Files**, create a private folder called `jugni` at the top level. Jugni does not create WebDAV directories. If you use a nested prefix, create each directory first.
3. Open **Files settings → WebDAV** and copy the [WebDAV URL](https://docs.nextcloud.com/server/latest/user_manual/en/files/access_webdav.html). Keep any installation subdirectory and the account ID in the URL.
4. In your account's **Personal settings → Security**, create an [app password](https://docs.nextcloud.com/server/latest/user_manual/en/session_management.html) named `Jugni Windows`. Save it immediately. Generate a separate password for each device.
5. Open **Settings → Jugni Cloud → Advanced storage → WebDAV**. The example uses a fictional account named `alex`.

| Jugni field | Example or value |
| --- | --- |
| Endpoint | `https://cloud.example.com/remote.php/dav/files/alex/` |
| Prefix | `jugni` |
| Username / access key | Your Nextcloud login, for example `alex` |
| Password / secret key | The app password for this device |
| Encryption secret (optional) | See the encryption section below |

Jugni appends the prefix to the endpoint. In this example it writes to `https://cloud.example.com/remote.php/dav/files/alex/jugni/library.json`. If you see `jugni/jugni`, remove the extra folder from the endpoint. A public share link or the browser's Files page will not work.

Other WebDAV servers need HTTPS, Basic authentication, and GET, PUT and DELETE access to a dedicated directory. Use the final URL directly because Jugni does not follow redirects.

## Advanced storage — Amazon S3

1. In the S3 console, [create a general purpose bucket](https://docs.aws.amazon.com/AmazonS3/latest/userguide/create-bucket-overview.html) dedicated to Jugni. Choose a unique name and record its region. Keep **Block all public access** enabled. Check storage, request and transfer costs.
2. In IAM, create a dedicated user for Jugni with no console access. Attach an identity policy like the example below. Replace **both** occurrences of `my-jugni-bucket` with the real bucket name. If you change the prefix, update the object resource too.
3. Under that user's **Security credentials**, [create an access key](https://docs.aws.amazon.com/IAM/latest/UserGuide/id_credentials_access-keys.html). Save both parts in a password manager. Never use root keys. Jugni currently requires a key pair and has no session-token field. If your organization requires temporary credentials, choose WebDAV instead.
4. In **Settings → Jugni Cloud → Advanced storage → S3**, enter the values below.

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": "s3:ListBucket",
      "Resource": "arn:aws:s3:::my-jugni-bucket"
    },
    {
      "Effect": "Allow",
      "Action": ["s3:GetObject", "s3:PutObject"],
      "Resource": "arn:aws:s3:::my-jugni-bucket/jugni/*"
    },
    {
      "Effect": "Allow",
      "Action": "s3:DeleteObject",
      "Resource": "arn:aws:s3:::my-jugni-bucket/jugni/probe-*"
    }
  ]
}
```

Bucket listing lets S3 return [404 for a missing object](https://docs.aws.amazon.com/AmazonS3/latest/API/API_GetObject.html) on first sync. This permission exposes object names across the bucket, which is why a dedicated bucket is preferable. Jugni needs deletion rights for temporary probes and any cleanup you request.

| Jugni field | Example or value |
| --- | --- |
| Endpoint | `https://s3.us-east-1.amazonaws.com` for the example region |
| Bucket | `my-jugni-bucket` |
| Region | `us-east-1` or your actual region |
| Prefix | `jugni` |
| Username / access key | IAM access key ID |
| Password / secret key | IAM secret access key |
| Encryption secret (optional) | See below |

Jugni uses [path-style requests](https://docs.aws.amazon.com/AmazonS3/latest/userguide/VirtualHosting.html) and Signature Version 4. Keep the bucket name out of the endpoint. For another S3-compatible service, confirm support for these requests and use its regional API endpoint. Use simple letters, numbers and hyphens for the prefix.

## S3 and WebDAV encryption and first sync

1. Decide on encryption **before the first sync**. For encrypted storage, generate a long, unique passphrase and save it separately from the provider credentials. Enter exactly the same **Encryption secret** on each device. Leaving it blank stores readable payloads. There is no passphrase recovery. To change encryption, start in a fresh prefix and keep the old one backed up.
2. Select **Test connection**. Jugni writes a temporary probe, reads it back and deletes it. **Connected** saves the configuration locally and enables scheduled sync. A successful probe does not verify the passphrase for an existing library.
3. On the first device, create a small test playlist. For audio transfer, use **Settings → Library → Add folder** on Windows or Android, then check **Upload** beside that folder under **Jugni Cloud**. Every eligible song in a checked folder can be uploaded.
4. Select **Sync now**. Wait for **Synced** and check **Last sync**. The provider should contain `jugni/library.json` and, if enabled, audio objects with long hash names. Do not rename or edit these objects.
5. On the second device, enter the same provider location, prefix and encryption secret. Use that device's credentials. Select **Test connection**, then **Sync now**. Check that the playlist appears. For uploaded audio, use **Make available offline** or play a cloud track to download it. Test one track before uploading your entire collection.

## Ongoing use and troubleshooting

**Sync at launch and every 30 minutes** runs while Jugni is active. To include closed sessions, enable **Allow scheduled sync after closing Jugni**. Windows registers a per-user scheduled task while you are signed in. Turn the option off before moving the executable. Android uses a periodic system job that may be deferred by battery restrictions or a force stop. Closed sessions sync the saved index. Open Jugni to scan new files. Wi-Fi and external power checks apply at the start of scheduled runs. **Sync now** bypasses both checks.

Update every device before uploading large songs. Files above 8 MiB use numbered objects. Retry an interrupted transfer with **Sync now** or **Make available offline**. Keep the same prefix, encryption settings and source file. Use **Clean old uploads** on the uploading device to delete unused versions after replacing audio. Pause all other clients first and back up your files. The cleanup only considers objects recorded as replaced by this device. It skips files still referenced by the library. **Disconnect** forgets credentials and clears upload selections. Local and remote copies remain.

Use **Sync now** before switching devices. Avoid editing the same playlist simultaneously because the newest whole record wins.

| Symptom | What to check |
| --- | --- |
| 301 or 302 | Use the final HTTPS API endpoint. Check the S3 region or WebDAV server path. |
| 401 or 403 | Check the app password or key pair, system clock, region and permissions. A probe needs delete access. First S3 sync also needs the missing-object response described above. |
| 404 or 409 on upload | Check that the WebDAV folder exists or that the bucket and prefix match the policy. |
| 412 | A conflicting update may have reached the provider. Sync again on one device at a time. |
| Connected but no music | Check **Upload** on the source device and run **Sync now** on the source, then the receiving device. |
| Decryption fails | Stop syncing. Check the exact location and original encryption secret before making any changes. |

To pause transfers, disable scheduled sync and uncheck upload folders. To disconnect a device, use **Disconnect** and revoke its app password or access key at the provider. Removing a local song, disabling uploads or removing a cached download does not clean old audio objects out of cloud storage. Keep independent backups. See [Sync format and limits](docs/SYNC_FORMAT.md) for conflict handling, memory use and encryption details.
