# HAR storage

Mocklet stores template HAR files on local disk or in S3-compatible object storage. Mock
endpoints, responses, users and settings always live in MySQL.

## Choosing a backend

Set `HAR_STORAGE` to `filesystem`, `s3` or `none`:

| Backend | When to use | Notes |
|---|---|---|
| `filesystem` | Single replica on a VM, Nomad host volume or Kubernetes `ReadWriteOnce` PVC (or multiple Kubernetes replicas on a `ReadWriteMany` PVC). | Stores files in `$MOCKLET_DATA_DIR/har` (`/data/har` by default). Must be backed up with MySQL. |
| `s3` | Multiple replicas (with Redis), or single replicas that prefer object storage over local volumes. | Works with AWS S3 and any S3-compatible service. |
| `none` | Installations that do not need stored recordings. | These answer `503 service_unavailable`: creating a template, uploading a revision, changing an entry, downloading the HAR, starting a browser replay, the recording of a defect step, and making a contract from a template. |

When `HAR_STORAGE` is unset, Mocklet selects a backend automatically:

1. If all five `S3_*` variables are set, it uses `s3`. If only some `S3_*` variables are
   set, startup fails and names the missing variables instead of falling back to disk.
2. Otherwise, it uses `filesystem` if `HAR_STORAGE_DIR` is set (in `--role=all`, it defaults
   to `$MOCKLET_DATA_DIR/har`). If neither `HAR_STORAGE` nor `HAR_STORAGE_DIR` is set and
   `/data/har` is not writable, Mocklet logs a warning and falls back to `none`. Explicit
   `HAR_STORAGE=filesystem` or `HAR_STORAGE_DIR` fails startup on directory errors.
3. Otherwise, it uses `none`.

## Filesystem storage

Mocklet runs as UID `1000` (`appuser`). Mount a persistent volume at `/data` (or the path
in `HAR_STORAGE_DIR`) owned by UID `1000`:

- At startup, Mocklet creates the directory (`0700` directories, `0600` files), verifies
  write access and deletes stale `.har-tmp-*` files older than one hour.
- Include `/data` in your backup schedule alongside MySQL so database records and HAR
  files match the same point in time.

## S3-compatible storage

All five variables are required when using `HAR_STORAGE=s3`:

| Variable | Purpose |
|---|---|
| `S3_ENDPOINT` | Full endpoint URL, including `https://`. |
| `S3_BUCKET` | Pre-existing bucket name. |
| `S3_REGION` | Bucket region (use `auto` where required by the provider, such as R2). |
| `S3_ACCESS_KEY_ID` | Access key ID. |
| `S3_SECRET_ACCESS_KEY` | Secret access key. |

How to supply them by deployment method:

- **Kubernetes (Helm)**: set `s3.enabled: true`, `s3.endpoint`, `s3.bucket`, `s3.region`,
  and `s3.existingSecret` (with keys `accessKeyId` and `secretAccessKey`). Set
  `persistence.enabled: false` when you no longer need a PVC. See the
  [Helm chart README](../charts/mocklet/README.md#scaling).
- **Nomad**: set `har_storage = "s3"` in `mocklet.vars.hcl` and add all five `S3_*` items
  to the Nomad Variable `nomad/jobs/mocklet`. See [Install on Nomad](nomad.md#scale-out).
- **Docker Compose**: `compose/docker-compose.yml` mounts `/data` by default. To use S3
  with Compose, add `HAR_STORAGE=s3` and the five `S3_*` variables to the `mocklet`
  service in a `docker-compose.override.yml` file.

### S3-compatible providers

Pre-create a private bucket with public access blocked, then configure `S3_ENDPOINT` and
`S3_REGION` according to your provider's documentation:

- **Amazon S3**: use the regional S3 endpoint (`https://s3.<region>.amazonaws.com`) and an
  IAM user or scoped credentials for the bucket. See the
  [Amazon S3 User Guide](https://docs.aws.amazon.com/AmazonS3/latest/userguide/Welcome.html).
- **MinIO**: set `S3_ENDPOINT` to your MinIO API URL (for example
  `https://minio.example.com`) and `S3_REGION` to the configured MinIO region. See the
  [MinIO documentation](https://docs.min.io/).
- **Cloudflare R2**: set `S3_ENDPOINT` to your account's R2 endpoint
  (`https://<account-id>.r2.cloudflarestorage.com`), `S3_REGION=auto`, and use an R2 API
  token scoped to the bucket. See
  [Cloudflare R2 S3 API compatibility](https://developers.cloudflare.com/r2/api/s3/api/).
- **Backblaze B2**: set `S3_ENDPOINT` to the bucket's S3 endpoint
  (`https://s3.<region>.backblazeb2.com`), match `S3_REGION`, and use an application key
  restricted to that bucket. See
  [Backblaze B2 S3-compatible API](https://www.backblaze.com/docs/cloud-storage-s3-compatible-api).
- **Google Cloud Storage**: GCS supports S3-compatible requests through its XML API at
  `https://storage.googleapis.com` using service account HMAC keys (set `S3_REGION=auto`).
  This is untested with Mocklet; recent AWS SDK checksum defaults are known to break some
  GCS requests, so test uploads before relying on it. See
  [GCS HMAC keys](https://cloud.google.com/storage/docs/authentication/hmackeys) and
  [Manage HMAC keys](https://cloud.google.com/storage/docs/howto/managing-hmac-keys).
- **Azure Blob Storage**: Azure Blob Storage does not provide an S3-compatible API. On
  Azure, run a single replica with a persistent disk volume, use a `ReadWriteMany` volume
  (such as Azure Files on AKS), or put an S3-compatible gateway in front of Blob Storage.

### Bucket permissions

Grant the Mocklet credentials only object read, write and delete permissions inside the
configured bucket (for example `s3:GetObject`, `s3:PutObject` and `s3:DeleteObject` on the
bucket's objects, plus `s3:ListBucket` if your provider or backup tooling requires it).
Mocklet does not create buckets or access other buckets. Enable bucket versioning or
replication for backups.

## Switching backends

Mocklet reads from only one active HAR backend at a time.

- Switching between `filesystem` and `s3`, or changing `S3_BUCKET`, does **not** migrate
  existing objects.
- Reading a template HAR recorded under a different backend or bucket fails with a
  bucket-mismatch error until the objects are migrated or the original backend is
  restored.

Choose `s3` before storing production templates if you plan to scale beyond one replica.

## Sizing the volume

A single HAR upload can be up to 110 MiB. The Helm chart starts with `persistence.size: 5Gi`,
which is enough for small evaluations. Size `/data` for the total template HAR files your
team keeps plus headroom for in-flight `.har-tmp-*` uploads and growth. Monitor disk
usage and expand the volume before it fills, or use S3 for multi-replica installs and
elastic capacity.

## MCP uploads

The optional [remote MCP server](mcp.md) keeps HAR files that AI clients upload through
a one-time link until a tool call passes them on to Mocklet or they expire
(`MCP_UPLOAD_TTL`). Mocklet then stores the template HAR in its own backend as usual. Set `MCP_UPLOAD_STORAGE`:

| Backend | When to use | Notes |
|---|---|---|
| `filesystem` | One MCP replica (the default) | Compose keeps files in a memory-backed `tmpfs` (`MCP_UPLOAD_TMPFS_SIZE`, default `512m`); Helm in an `emptyDir` (`mcp.uploadDirSizeLimit`, default `1Gi`); Nomad in the allocation directory. Files are lost on restart, which only cancels pending uploads. |
| `s3` | More than one MCP replica | Same five `S3_*` settings as HAR storage. Compose: `MCP_S3_*` in `.env`. Helm: `mcp.uploadStorage: s3` uses the `s3.*` connection; `mcp.s3Bucket` names another bucket. Nomad: `mcp_upload_storage = "s3"` uses the `S3_*` items; `mcp_s3_bucket` names another bucket. |

Uploads use the key prefix `mcp-uploads/` (`MCP_UPLOAD_PREFIX`), so they can share the
HAR bucket. Add a lifecycle rule that deletes objects under that prefix after one day,
or use a separate bucket (for example `mocklet-mcp-uploads`) with such a rule and S3
credentials limited to it. The rule removes abandoned uploads. Uploads do not need
backups.
