#!/usr/bin/env bash

set -euo pipefail

source_path='d0967ead-1a8f-4e9c-b580-e22dd27a70b5:/Basic_Sciences/Phys/ContractorLab/Projects/Lily/HeadFixedTask/'
destination_path='d5990400-6d04-11e5-ba46-22000b92c6ec:/scratch/jma819/reachTask/'

transfer_options=(
  --recursive
  --exclude '*.[aA][vV][iI]'
  --sync-level checksum
  --preserve-mtime
  --encrypt-data
  --label 'FSMResfiles to Quest - HeadFixedTask (no AVI)'
)

usage() {
  printf 'Usage: bash %s [--dry-run]\n' "$0"
}

if [[ $# -gt 1 ]]; then
  usage >&2
  exit 2
fi

case "${1:-}" in
  --dry-run)
    exec globus transfer "$source_path" "$destination_path" "${transfer_options[@]}" --dry-run
    ;;
  --help|-h) usage; exit 0 ;;
  '') ;;
  *) usage >&2; exit 2 ;;
esac

task_id=$(globus transfer "$source_path" "$destination_path" "${transfer_options[@]}" \
  --jmespath task_id --format UNIX)
printf 'Globus task ID: %s\n' "$task_id"
wait_status=0
globus task wait "$task_id" --polling-interval 10 || wait_status=$?
globus task show "$task_id"
exit "$wait_status"
