# Sync format v1

Jugni Cloud stores the same library object in a per-user PostgreSQL JSONB row. The client sends the revision it read with every update and retries conflicts on the next sync. Authenticated Cloudinary raw assets are scoped by Supabase user ID. Audio parts and separate cover images use SHA-256 names. Cloudinary credentials live only in Edge Function secrets. See [setup](../cloud_sync.md). The optional passphrase and library.json file described below apply to advanced providers.

Use a dedicated HTTPS endpoint and prefix (default `jugni`). WebDAV requires a pre-created directory and Basic auth. S3 uses path-style URLs and SigV4 with a region. The connection test creates, reads and deletes a unique probe. Endpoint credentials are stored with flutter_secure_storage. They are excluded from state and JSON backups.

`library.json` is a UTF-8 map. Every key has a device identifier, UTC epoch timestamp in microseconds and a JSON value. For example,

```json
{
  "list:Evening":{"device":"a","ts":123,"value":{"ids":["song:abc","song:def"]}},
  "like:song:abc":{"device":"b","ts":124,"value":null}
}
```

A null value is a persistent deletion marker. Higher timestamp wins per key. The lexicographically larger device ID wins a tie. Lists and settings each merge as one record. Smart playlist definitions use the smart prefix. Other prefixes are play, mix, edit, recipe, words and cloud. The local song index, file paths used for scanning, queue, undo history, timers and connection options remain device-specific. Absolute paths in user-authored overrides may not resolve on another device.

For account creation and first sync, see [Cloud sync](../cloud_sync.md).

Windows filesystem scans initially identify songs by SHA-256 of file bytes. Android document folders use a digest of the document authority and ID. Local edits retain the existing ID. Imported videos use a YouTube ID. A missing entry or URL may initially be identified by a path digest. Different scan methods, re-encoding, independent edits and different missing paths can prevent matching.

A sync reads remote state, merges it, uploads changed audio from opted-in folders, then writes state with a conditional request when an ETag is available. A conflict requires another sync. Providers ignoring conditions can lose concurrent updates. File objects are named by SHA-256. The cloud record carries the hash, filename and metadata. Offline downloads are verified before registration. Removing a cached copy retains the remote object. Removing a mirror does not delete old cloud files.

Optional encryption uses the Dart cryptography package. A nonempty encryption secret enables AES-256-GCM on state and audio payloads. Each object begins with ASCII `JUGNI01`, a random 16-byte salt, then the 12-byte nonce, ciphertext and 16-byte authentication tag. The object name is authenticated as additional data. PBKDF2-HMAC-SHA256 derives 256 bits with 600,000 iterations. The secret stays in secure storage. Use a fresh prefix and the same passphrase on all devices. There is no recovery or migration. This protects payloads only. The provider still sees object names (including hashes), sizes and timing. Unencrypted mode allows the provider to read metadata, lyrics and audio. Backups on disk are plaintext. Use only trusted storage. Transfers retry with backoff. Files up to 8 MiB use their SHA-256 name. Larger files use a parts count in the cloud record and objects named `<hash>.part0`, `<hash>.part1` and so on. Each part is encrypted independently when enabled. This is Jugni's own multipart format for both providers. Earlier clients cannot download split files. Upload checkpoints are device-local and the client checks existing parts with HEAD on resume. The receiver resumes a partial file at a complete part boundary, verifies the full SHA-256 and renames it before registration. Legacy single objects and library.json still buffer in memory.

Successful state updates record replaced object names for optional cleanup. This does not list a bucket, collect interrupted uploads that never reached the library, or delete provider version history. Cleanup checks local and remote references, but cannot lock other clients. Pause them first. Scheduled background sync uses the last indexed folders and metadata. It cannot guarantee exact timing or run after an Android force stop until you reopen Jugni. Back up independently.
