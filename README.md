
Automatically create daily MongoDB backups in Kubernetes.

Configuration options:

- `MONGO_HOST` - service host
- `MONGO_DB` - (optional). Omitting this environment variable will result in the backup of _all_ databases
- `BACKUPS_GS_BUCKET` target Google Cloud storage bucket for backups
- `MONGO_URI` - (optional) connection string, used instead of `MONGO_HOST`
- `HEARTBEAT_URL` - (optional) pinged after a successful upload
- `COMPRESSION` - (optional) `gzip` (default, `.tar.gz`) or `zstd` (`.archive.zst`). mongodump's gzip runs on one core; zstd runs on `ZSTD_THREADS` cores (default 4)
- `READ_PREFERENCE` - (optional) passed to mongodump as `--readPreference`, e.g. `secondaryPreferred` to keep the dump off the primary
- `STREAM_UPLOAD` - (optional, experimental) `true` streams the dump straight to the bucket instead of writing it to `/workdir/data` first, so no large disk is needed. Default `false`. See [Streaming](#streaming-experimental)

The job fails, uploads nothing and skips the heartbeat when mongodump fails. With `STREAM_UPLOAD=true` a failed dump can leave a truncated object, see below.

### Streaming (experimental)

With `STREAM_UPLOAD=true` the dump is piped straight to its final name in the bucket. Things to know:

- If the dump fails partway, a truncated object is created under the real backup name. The job tries to delete it, and still fails and skips the heartbeat. If the delete fails or the job is killed, the object can be left behind: after a failed run, check for it and delete it before running again.
- A slow upload slows mongodump down, which keeps cursors open for longer and widens the window over which collections are read.
- gcloud can only retry the chunk it holds in memory. If that fails, the whole dump has to restart.
- mongodump, compression and upload run at the same time, so allow more memory and CPU than without streaming.
- A single object can be at most 5TiB.

Restore:

- gzip: `mongorestore --gzip --archive=mongo-<db>-<date>.tar.gz`
- zstd: `zstd -dc mongo-<db>-<date>.archive.zst | mongorestore --archive`
