# rclone, with "here" for the trial's own storage and "from" for where events are fetched from. For setup and refresh.
. ./s3.env
export RCLONE_CONFIG_HERE_TYPE=s3 RCLONE_CONFIG_HERE_PROVIDER=Other RCLONE_CONFIG_HERE_ENDPOINT=http://172.30.7.10:7070 RCLONE_CONFIG_HERE_REGION=us-east-1
export RCLONE_CONFIG_HERE_ACCESS_KEY_ID=$ROOT_ACCESS_KEY RCLONE_CONFIG_HERE_SECRET_ACCESS_KEY=$ROOT_SECRET_KEY
rclone() { docker run --rm ${STDIN:+-i} --network trial_inside $(env | sed -n 's/^\(RCLONE_[A-Z_]*\)=.*/-e \1/p') rclone/rclone:1.76.1 --config /dev/null "$@"; }
