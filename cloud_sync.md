# Connect Jugni to cloud storage

For the simplest setup, use **Nextcloud with WebDAV**. If you already manage an AWS account, use **Amazon S3**. Choose one provider per library. Jugni connects to one location at a time.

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

## Option 1 — Nextcloud WebDAV

1. [Choose a Nextcloud provider](https://nextcloud.com/sign-up/) with WebDAV support or use an existing Nextcloud server. Create an account and sign in. Check its storage quota before uploading music.
2. In **Files**, create a private folder called `jugni` at the top level. Jugni does not create WebDAV directories. If you use a nested prefix, create each directory first.
3. Open **Files settings → WebDAV** and copy the [WebDAV URL](https://docs.nextcloud.com/server/latest/user_manual/en/files/access_webdav.html). Keep any installation subdirectory and the account ID in the URL.
4. In your account's **Personal settings → Security**, create an [app password](https://docs.nextcloud.com/server/latest/user_manual/en/session_management.html) named `Jugni Windows`. Save it immediately. Generate a separate password for each device.
5. Open **Jugni → Settings → Self-hosted sync → WebDAV** and fill in the following fields. The example uses a fictional account named `alex`.

| Jugni field | Example or value |
| --- | --- |
| Endpoint | `https://cloud.example.com/remote.php/dav/files/alex/` |
| Prefix | `jugni` |
| Username / access key | Your Nextcloud login, for example `alex` |
| Password / secret key | The app password for this device |
| Encryption secret (optional) | See the encryption section below |

Jugni appends the prefix to the endpoint. In this example it writes to `https://cloud.example.com/remote.php/dav/files/alex/jugni/library.json`. If you see `jugni/jugni`, remove the extra folder from the endpoint. A public share link or the browser's Files page will not work.

Other WebDAV servers need HTTPS, Basic authentication, and GET, PUT and DELETE access to a dedicated directory. Use the final URL directly because Jugni does not follow redirects.

## Option 2 — Amazon S3

1. In the S3 console, [create a general purpose bucket](https://docs.aws.amazon.com/AmazonS3/latest/userguide/create-bucket-overview.html) dedicated to Jugni. Choose a unique name and record its region. Keep **Block all public access** enabled. Check storage, request and transfer costs.
2. In IAM, create a dedicated user for Jugni with no console access. Attach an identity policy like the example below. Replace **both** occurrences of `my-jugni-bucket` with the real bucket name. If you change the prefix, update the object resource too.
3. Under that user's **Security credentials**, [create an access key](https://docs.aws.amazon.com/IAM/latest/UserGuide/id_credentials_access-keys.html). Save both parts in a password manager. Never use root keys. Jugni currently requires a key pair and has no session-token field. If your organization requires temporary credentials, choose WebDAV instead.
4. In **Jugni → Settings → Self-hosted sync → S3**, enter the values below.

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

## Encryption and the first sync

1. Decide on encryption **before the first sync**. For encrypted storage, generate a long, unique passphrase and save it separately from the provider credentials. Enter exactly the same **Encryption secret** on each device. Leaving it blank stores readable payloads. There is no passphrase recovery. To change encryption, start in a fresh prefix and keep the old one backed up.
2. Select **Test connection**. Jugni writes a temporary probe, reads it back and deletes it. **Connected** saves the configuration locally and enables scheduled sync. A successful probe does not verify the passphrase for an existing library.
3. On the first device, create a small test playlist. For audio transfer, use **Settings → Library → Add folder** on Windows or Android, then check **Upload** beside that folder under **Self-hosted sync**. Every eligible song in a checked folder can be uploaded.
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
