#!/bin/bash
set -euo pipefail

MONGO_URI=${MONGO_URI:-}
MONGO_HOST=${MONGO_HOST:-}
MONGO_DB=${MONGO_DB:-}
HEARTBEAT_URL=${HEARTBEAT_URL:-}
COMPRESSION=${COMPRESSION:-gzip}
ZSTD_THREADS=${ZSTD_THREADS:-4}
READ_PREFERENCE=${READ_PREFERENCE:-}
STREAM_UPLOAD=${STREAM_UPLOAD:-false}

DATE_STR=`date +%Y-%m-%d-%H-%M`
TARGET_DIR=/workdir/data/archive
TARGET_PATH=$TARGET_DIR/$TARGET_FILENAME

case "$COMPRESSION" in
    gzip) TARGET_FILENAME=mongo-$MONGO_DB-$DATE_STR.tar.gz ;;
    zstd) TARGET_FILENAME=mongo-$MONGO_DB-$DATE_STR.archive.zst ;;
    *)
        echo "Error: COMPRESSION must be gzip or zstd, got '$COMPRESSION'"
        exit 1
        ;;
esac

if [[ "$STREAM_UPLOAD" != "true" && "$STREAM_UPLOAD" != "false" ]]; then
    echo "Error: STREAM_UPLOAD must be true or false, got '$STREAM_UPLOAD'"
    exit 1
fi

if [[ -z "$MONGO_URI" && -z "$MONGO_HOST" ]]; then
    echo "Error: Both MONGO_URI and MONGO_HOST are empty"
    exit 1
fi

if ! gcloud storage ls gs://$BACKUPS_GS_BUCKET > /dev/null; then
    echo "Expected valid storage bucket at BACKUPS_GS_BUCKET"
    exit 1
fi

echo "Starting backup"
echo $DATE_STR > /workdir/data/backup.start.date

rm -f /workdir/data/backup.date
rm -rf $TARGET_DIR
mkdir -p $TARGET_DIR

CONNECTION_ARGS="-h ${MONGO_HOST}"
if [[ -n "$MONGO_URI" ]]; then
    CONNECTION_ARGS="--uri ${MONGO_URI}"
else
    if [[ -n "$MONGO_DB" ]]; then
        CONNECTION_ARGS+=" -d ${MONGO_DB}"
    fi
fi
if [[ -n "$READ_PREFERENCE" ]]; then
    CONNECTION_ARGS+=" --readPreference=${READ_PREFERENCE}"
fi

dump_to_stdout() {
    if [[ "$COMPRESSION" == "zstd" ]]; then
        mongodump $CONNECTION_ARGS --archive | zstd -q -T"$ZSTD_THREADS"
    else
        mongodump $CONNECTION_ARGS --gzip --archive
    fi
}

# gcloud treats end of input as success, so a failed dump still leaves a
# truncated object under the real backup name. Try to remove it.
stream_backup() {
    local target="gs://$BACKUPS_GS_BUCKET/$TARGET_FILENAME"

    if ! dump_to_stdout | gcloud storage cp - "$target"; then
        echo "Error streaming backup to Google Storage!!"
        gcloud storage rm "$target" || echo "Could not remove $target, if it exists it is incomplete: do not restore from it"
        return 1
    fi
}

echo "Performing backup..."
if [[ "$STREAM_UPLOAD" == "true" ]]; then
    if ! stream_backup; then
        exit 1
    fi
else
    if [[ "$COMPRESSION" == "zstd" ]]; then
        mongodump $CONNECTION_ARGS --archive | zstd -q -T"$ZSTD_THREADS" -o "$TARGET_PATH"
    else
        mongodump $CONNECTION_ARGS --gzip --archive="$TARGET_PATH"
    fi

    if ! gcloud storage cp "$TARGET_PATH" "gs://$BACKUPS_GS_BUCKET/$TARGET_FILENAME"; then
        echo "Error copying file to Google Storage!!"
        exit 1
    fi
fi

rm -rf $TARGET_DIR

DATE_STR=`date +%Y-%m-%d-%H-%M`
echo $DATE_STR > /workdir/data/backup.date

gcloud storage cp /workdir/data/backup.date gs://$BACKUPS_GS_BUCKET/

if [[ -n "$HEARTBEAT_URL" ]]; then
    # A failed ping must not retry the whole backup.
    curl -I "$HEARTBEAT_URL" || echo "Heartbeat ping failed"
fi
