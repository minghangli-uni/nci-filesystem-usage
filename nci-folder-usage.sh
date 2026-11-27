#!/usr/bin/env bash
set -euo pipefail

folder="."
output_format="auto"

usage() {
  cat <<'EOF'
Usage:
  nci-folder-usage.sh [options] [FOLDER]

Report unique inodes and allocated space for one folder using a single
filesystem traversal. FOLDER defaults to the current directory.

Options:
  -F, --format FORMAT   auto, table, or tsv (default: auto)
  -h, --help            Show this help

Examples:
  ./nci-folder-usage.sh
  ./nci-folder-usage.sh /scratch/tm70/$USER
  ./nci-folder-usage.sh --format table /g/data/tm70/$USER
  ./nci-folder-usage.sh --format tsv /path/to/folder > usage.tsv

Notes:
  - SPACE_USED is based on allocated 512-byte filesystem blocks.
  - Hard-linked paths are counted once by device and inode.
  - Symbolic links are counted but are not followed.
  - Mounted filesystems below FOLDER are not traversed.
EOF
}

die() {
  printf 'Error: %s\n' "$*" >&2
  exit 2
}

while (($#)); do
  case "$1" in
    -F|--format)
      (($# >= 2)) || die "$1 requires a value"
      output_format=$2
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    --)
      shift
      (($# <= 1)) || die "only one folder may be specified"
      if (($# == 1)); then
        folder=$1
        shift
      fi
      ;;
    -*)
      die "unknown option: $1"
      ;;
    *)
      [[ "$folder" == "." ]] || die "only one folder may be specified"
      folder=$1
      shift
      ;;
  esac
done

case "$output_format" in
  auto|table|tsv) ;;
  *) die "--format must be auto, table, or tsv" ;;
esac

[[ -d "$folder" ]] || die "folder does not exist or is not a directory: $folder"

for command_name in find awk realpath; do
  command -v "$command_name" >/dev/null 2>&1 \
    || die "required command not found: $command_name"
done

if [[ "$output_format" == "table" || ("$output_format" == "auto" && -t 1) ]]; then
  command -v column >/dev/null 2>&1 || die "required command not found: column"
fi

folder=$(realpath -e -- "$folder")

format_output() {
  case "$output_format" in
    table)
      column -t -s $'\t'
      ;;
    tsv)
      cat
      ;;
    auto)
      if [[ -t 1 ]]; then
        column -t -s $'\t'
      else
        cat
      fi
      ;;
  esac
}

{
  printf 'FOLDER\tINODES\tSPACE_USED\n'
  find "$folder" -xdev -printf '%D\t%i\t%b\n' |
    awk -F '\t' -v folder="$folder" '
      function human(bytes, i) {
        split("KB MB GB TB PB", unit, " ")
        bytes /= 1024
        for (i = 1; bytes >= 1024 && i < 5; i++) bytes /= 1024
        return sprintf("%.2f %s", bytes, unit[i])
      }
      {
        key = $1 SUBSEP $2
        if (!seen[key]++) {
          inodes++
          blocks += $3
        }
      }
      END {
        bytes = blocks * 512
        printf "%s\t%d\t%s\n", folder, inodes, human(bytes)
      }
    '
} | format_output
