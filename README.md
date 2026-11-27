# NCI Filesystem Usage

Command-line tools for inspecting and ranking NCI filesystem usage reports by
project, filesystem, Unix group, owner, inode count, allocated space, and
logical size.

## Requirements

- `nci-files-report`
- `jq`
- `getent`
- Bash 4 or newer

These commands are available on NCI Gadi.

## Ranking script

`nci-filesystem-ranking.sh` queries NCI's periodically generated filesystem
inventory. It emits one row for each filesystem/project/group/owner
combination.

Show help:

```bash
./nci-filesystem-ranking.sh --help
```

Rank project `tm70` on GDATA by inode count:

```bash
./nci-filesystem-ranking.sh \
  --project tm70 \
  --filesystem gdata \
  --sort-by inodes
```

Rank by allocated space and show only selected columns:

```bash
./nci-filesystem-ranking.sh \
  --project tm70 \
  --filesystem scratch \
  --sort-by allocated \
  --top 20 \
  --columns rank,project,group,owner,space_used,count
```

## Output columns

- `RANK`
- `FILESYSTEM`
- `SCAN_DATE`
- `PROJECT`
- `GROUP`
- `OWNER`
- `UID`
- `GID`
- `SPACE_USED`
- `TOTAL_SIZE`
- `COUNT`

All columns are shown by default. Use `--columns` with a comma-separated list
to select a subset.

## Important reporting detail

The results come from NCI's periodic filesystem inventory and are estimates,
not live quota values. A user can appear on multiple rows when their files use
different Unix ownership groups.
