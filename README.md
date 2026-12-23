# zenodo-uploader

Bash scripts for uploading **very large files (100+ GB in total) to a Zenodo
draft** through a relay server, built for a real 150.8 GB dataset release
([RDB_LC, DOI 10.5281/zenodo.25537155](https://doi.org/10.5281/zenodo.25537155)).

Direct upload from a home/office connection kept failing on multi-GB files,
so the data was staged onto a small VPS in Europe (close to Zenodo's
infrastructure) by FTP, and this pipeline pushed it the rest of the way:
19 files, 150.8 GB, finished in about 5 hours of unattended running.

## How it works

| Script | Role |
|---|---|
| `zenodo_one.sh` | Upload one file: create entry → `PUT .../content` (single stream) → `POST .../commit`, with retries and a final status/checksum verification. |
| `zenodo_feeder.sh` | Queue feeder: keeps up to N uploads in parallel; launches a file only after it fully arrived (optional FTP-log check) **and** its MD5 matches your `MD5SUMS`. |
| `zenodo_janitor.sh` | Disk janitor: once a file is `completed` in the draft, deletes the local copy **only if** its MD5 equals Zenodo's checksum. |

## Lessons baked in (learned the hard way)

- Use the **new records API** (`/api/records/<id>/draft/files`), not the legacy
  deposit API.
- **Multipart upload is rejected** for personal access tokens — use a single
  streamed `PUT` (`curl -T`).
- If a `PUT` breaks midway, Zenodo **discards the pending entry**; re-create
  the entry before retrying, or the next `PUT` returns 404.
- Run **only one uploader per file** — two processes fighting over one entry
  corrupt each other's progress.
- Never delete a local file on trust: compare MD5 against the checksum
  Zenodo reports after commit.

## Usage

```bash
export ZENODO_TOKEN_FILE=~/.zenodo_token   # file containing your token
export ZENODO_RECORD_ID=25537155           # your draft record id
export UPLOAD_DIR=/data/uploads

./zenodo_one.sh bigfile.tif /data/uploads/bigfile.tif

printf 'a.tif\nb.tif\n' > queue.txt        # plus MD5SUMS in $UPLOAD_DIR
./zenodo_feeder.sh queue.txt
./zenodo_janitor.sh                        # optional, frees disk as files land
```

## 中文说明

把 100 GB 级数据可靠传上 Zenodo 的三件套脚本，源自 RDB_LC 数据集
（150.8 GB、19 个文件）的真实发布：本地直传屡屡中断，改走欧洲中转
服务器接力——文件先经 FTP 到中转机，feeder 按 MD5SUMS 校验后以最多
6 并发启动单文件上传（建条目 → 单流 PUT → commit），janitor 在
Zenodo 侧校验和与本地 MD5 一致后才删本地文件腾磁盘。全程无人值守，
约 5 小时传完。

## License

MIT
