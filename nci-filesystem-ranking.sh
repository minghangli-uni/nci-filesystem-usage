#!/usr/bin/env bash
set -euo pipefail

project="tm70"
filesystem="scratch"
sort_by="inodes"
group_filter=""
top=0
columns="all"
output_format="auto"

usage() {
  cat <<'EOF'
Usage:
  nci-filesystem-ranking.sh [options]

Options:
  -p, --project PROJECT       NCI project (default: tm70)
  -f, --filesystem FS        Filesystem, such as gdata or scratch
                             (default: scratch)
  -s, --sort-by COLUMN       inodes, allocated, or logical
                             (default: inodes)
  -g, --group GROUP          Only include this Unix group (name or GID)
  -n, --top N                Show top N; 0 means all (default: 0)
  -c, --columns LIST         Comma-separated output columns (default: all)
  -F, --format FORMAT        auto, table, or tsv (default: auto)
  -h, --help                 Show this help

Output columns:
  RANK  FILESYSTEM  SCAN_DATE  PROJECT  GROUP  OWNER  UID  GID
  SPACE_USED  TOTAL_SIZE  COUNT

Examples:
  ./nci-filesystem-ranking.sh
  ./nci-filesystem-ranking.sh -p tm70 -f gdata -s inodes
  ./nci-filesystem-ranking.sh -p tm70 -f scratch -s allocated --top 20
  ./nci-filesystem-ranking.sh -p tm70 -f gdata -g tm70 -s logical
  ./nci-filesystem-ranking.sh -p tm70 -f gdata -c rank,owner,count,space_used
  ./nci-filesystem-ranking.sh -p tm70 -f scratch -F table

Shell variables can be passed safely:
  ./nci-filesystem-ranking.sh --project "$project" \
    --filesystem "$filesystem" --sort-by "$order"

Notes:
  SPACE_USED = blocks actually allocated by the filesystem.
  TOTAL_SIZE = sum of logical file sizes reported by the data inventory.
  COUNT      = inode/file count reported by the data inventory.
  One row is emitted per filesystem/project/group/owner combination.
  An owner can therefore appear more than once when its files use several groups.
  Column names are case-insensitive. Aliases: inodes=count,
  allocated_space=space_used, logical_size=total_size, fs=filesystem.
  auto format aligns output on a terminal and emits TSV when redirected.
  Results come from NCI's periodic scan and are estimates, not live counts.
EOF
}

die() {
  printf 'Error: %s\n' "$*" >&2
  exit 2
}

while (($#)); do
  case "$1" in
    -p|--project)
      (($# >= 2)) || die "$1 requires a value"
      project=$2
      shift 2
      ;;
    -f|--filesystem)
      (($# >= 2)) || die "$1 requires a value"
      filesystem=$2
      shift 2
      ;;
    -s|--sort-by)
      (($# >= 2)) || die "$1 requires a value"
      sort_by=$2
      shift 2
      ;;
    -g|--group)
      (($# >= 2)) || die "$1 requires a value"
      group_filter=$2
      shift 2
      ;;
    -n|--top)
      (($# >= 2)) || die "$1 requires a value"
      top=$2
      shift 2
      ;;
    -c|--columns)
      (($# >= 2)) || die "$1 requires a value"
      columns=$2
      shift 2
      ;;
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
      (($# == 0)) || die "unexpected positional arguments: $*"
      ;;
    -*)
      die "unknown option: $1"
      ;;
    *)
      die "unexpected positional argument: $1"
      ;;
  esac
done

[[ -n "$project" ]] || die "project must not be empty"
[[ -n "$filesystem" ]] || die "filesystem must not be empty"
[[ "$top" =~ ^[0-9]+$ ]] || die "--top must be a non-negative integer"

case "$output_format" in
  auto|table|tsv) ;;
  *) die "--format must be auto, table, or tsv" ;;
esac

case "$sort_by" in
  inodes|inode|count)
    sort_column=6
    sort_label="COUNT"
    ;;
  allocated|space|space_used)
    sort_column=7
    sort_label="SPACE_USED"
    ;;
  logical|size|total_size)
    sort_column=8
    sort_label="TOTAL_SIZE"
    ;;
  *)
    die "--sort-by must be inodes, allocated, or logical"
    ;;
esac

for command_name in nci-files-report jq getent sort awk; do
  command -v "$command_name" >/dev/null 2>&1 \
    || die "required command not found: $command_name"
done

if [[ "$output_format" == "table" || ("$output_format" == "auto" && -t 1) ]]; then
  command -v column >/dev/null 2>&1 || die "required command not found: column"
fi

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

# nci-files-report cannot combine its --project and --group selectors. Query
# the project, then optionally filter its JSON records by Unix GID here.
group_gid_json=null
if [[ -n "$group_filter" ]]; then
  if [[ "$group_filter" =~ ^[0-9]+$ ]]; then
    group_gid_json=$group_filter
  else
    group_entry=$(getent group "$group_filter" || true)
    [[ -n "$group_entry" ]] || die "Unix group not found: $group_filter"
    group_gid_json=$(cut -d: -f3 <<<"$group_entry")
  fi
fi

{
  printf '# project=%s filesystem=%s sort_by=%s' \
    "$project" "$filesystem" "$sort_label"
  if [[ -n "$group_filter" ]]; then
    printf ' group=%s(gid=%s)' "$group_filter" "$group_gid_json"
  fi
  printf '\n'
} >&2
{
printf 'RANK\tFILESYSTEM\tSCAN_DATE\tPROJECT\tGROUP\tOWNER\tUID\tGID\tSPACE_USED\tTOTAL_SIZE\tCOUNT\n'

rank=0
nci-files-report \
  --project "$project" \
  --filesystem "$filesystem" \
  --json |
jq -r --argjson group_gid "$group_gid_json" '
  map(select($group_gid == null or .gid == $group_gid)) |
  group_by([.fs, .project, .gid, .uid])[] |
  [
    .[0].fs,
    (.[0].scan_time | split("T")[0]),
    .[0].project,
    .[0].gid,
    .[0].uid,
    (map(.count.single + .count.multiple) | add),
    (map(.blocks.single + .blocks.multiple) | add),
    (map(.size.single + .size.multiple) | add)
  ] |
  @tsv
' |
sort -t $'\t' -k"${sort_column},${sort_column}nr" -k1,1n |
awk -F '\t' -v top="$top" 'top == 0 || NR <= top' |
while IFS=$'\t' read -r fs scan_date row_project gid uid count blocks size; do
  passwd_entry=$(getent passwd "$uid" || true)
  name=${passwd_entry%%:*}
  [[ -n "$name" ]] || name="uid:$uid"

  group_entry=$(getent group "$gid" || true)
  group_name=${group_entry%%:*}
  [[ -n "$group_name" ]] || group_name="gid:$gid"

  awk \
    -v rank="$((++rank))" \
    -v fs="$fs" \
    -v scan_date="$scan_date" \
    -v project="$row_project" \
    -v group_name="$group_name" \
    -v name="$name" \
    -v uid="$uid" \
    -v gid="$gid" \
    -v count="$count" \
    -v blocks="$blocks" \
    -v size="$size" '
      function human(x, i) {
        split("B KiB MiB GiB TiB PiB", unit, " ")
        for (i = 1; x >= 1024 && i < 6; i++) {
          x /= 1024
        }
        return sprintf("%.2f %s", x, unit[i])
      }
      BEGIN {
        printf "%d\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%.0f\n",
               rank, fs, scan_date, project, group_name, name, uid, gid,
               human(blocks * 512), human(size), count
      }
    '
done
} |
awk -F '\t' -v OFS='\t' -v requested="$columns" '
  function normalise(name) {
    gsub(/^[[:space:]]+|[[:space:]]+$/, "", name)
    name = tolower(name)
    if (name == "inode" || name == "inodes") name = "count"
    if (name == "allocated" || name == "allocated_space") name = "space_used"
    if (name == "logical" || name == "logical_size") name = "total_size"
    if (name == "fs") name = "filesystem"
    if (name == "user") name = "owner"
    return name
  }
  function emit(    i, text) {
    text = $(selected[1])
    for (i = 2; i <= selected_count; i++) text = text OFS $(selected[i])
    print text
  }
  NR == 1 {
    for (i = 1; i <= NF; i++) index_by_name[tolower($i)] = i
    if (tolower(requested) == "all") {
      for (i = 1; i <= NF; i++) selected[++selected_count] = i
    } else {
      item_count = split(requested, items, ",")
      for (i = 1; i <= item_count; i++) {
        key = normalise(items[i])
        if (!(key in index_by_name)) {
          printf "Error: unknown column: %s\n", items[i] > "/dev/stderr"
          exit 2
        }
        selected[++selected_count] = index_by_name[key]
      }
    }
    emit()
    next
  }
  { emit() }
' |
format_output
