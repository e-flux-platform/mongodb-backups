
Automatically create daily MongoDB backups in Kubernetes.

Configuration options:

- `MONGO_HOST` - service host
- `MONGO_DB` - (optional). Omitting this environment variable will result in the backup of _all_ databases
- `BACKUPS_GS_BUCKET` target Google Cloud storage bucket for backups
- `MONGO_URI` - (optional) connection string, used instead of `MONGO_HOST`
- `HEARTBEAT_URL` - (optional) pinged after a successful upload
- `COMPRESSION` - (optional) `gzip` (default, `.tar.gz`) or `zstd` (`.archive.zst`). mongodump's gzip runs on one core; zstd runs on `ZSTD_THREADS` cores (default 4)
- `READ_PREFERENCE` - (optional) passed to mongodump as `--readPreference`, e.g. `secondaryPreferred` to keep the dump off the primary

The job fails, uploads nothing and skips the heartbeat when mongodump fails.

Restore:

- gzip: `mongorestore --gzip --archive=mongo-<db>-<date>.tar.gz`
- zstd: `zstd -dc mongo-<db>-<date>.archive.zst | mongorestore --archive`
