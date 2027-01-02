# Nextcloud on Kubernetes: self-hosted files with tested recovery

> Last updated: January 2027

Self-hosted file storage and sync on a single-node Talos Linux cluster. This write-up covers the storage migration, nightly backups, a recovery onto a replacement drive and the faults fixed along the way.


![Nextcloud and backup workloads](screenshots/OverviewNextcloud.png)

## Environment

| Component | Detail |
|---|---|
| Host | Lenovo ThinkCentre M710q, Intel Core i5-6400T, 16 GB RAM |
| Platform | Talos Linux 1.13.3, Kubernetes 1.35.0 |
| Application | Nextcloud 34, custom image with ffmpeg, pinned by digest |
| Database and cache | PostgreSQL 15 on the SSD, Redis 7 |
| Background jobs | Cron sidecar |
| File data | Static PersistentVolume on a USB data drive |
| Access | LAN service and Tailscale |
| Backup | Nightly CronJob to a second drive: file snapshots and database dumps |

## Architecture

```
LAN / Tailscale
      |
  Nextcloud + cron ---- Redis
      |          \
      |           PostgreSQL (SSD)
      |
  File data (USB data drive)
      |
  Nightly CronJob ----> Backup drive (snapshots and dumps)
```
![Nextcloud and backup workloads](screenshots/pods.png)

## Files

- [Manifest](nextcloud.yaml): namespace, volumes, database, cache, application and services
- [Dockerfile](docker/Dockerfile): the Nextcloud image with ffmpeg added
- [Restore test pod](../backup/restore-test.yaml)
- [Secret templates](../../secret-templates/): placeholder values only

## Backup and recovery

**Restore test (November 2026).** I loaded the latest database dump into a throwaway PostgreSQL pod. The file record count, 4,853, matched the live database.

**Recovery after a failing drive (November 2026).** The data drive began to fail. I fitted a 2 TB replacement, provisioned it as a Talos volume and restored from the 21 November snapshot. Nextcloud came back working with its files intact.

The restore was not flawless. The backup drive had read errors of its own: one item in the Nextcloud trash could not be read, nor could two files in a separate shared media folder. I then replaced the backup drive, seeded the new one and checked the snapshot and database dumps.

![Restore test, January 2027](screenshots/restore-test.png)

## Storage migration

Moved about 84 GB from the original volume to a USB drive with `rsync`, keeping the old volume for rollback. The database stayed on the SSD.

## Faults diagnosed

| How it showed up | Cause | Fix |
|---|---|---|
| Warnings in the administrator log: background jobs crashing | The Carnet app expected a logged-in user, which cron does not have | Disabled the app |
| An uploaded video did not convert | A wrapper script had lost its execute permission | Restored it with `chmod +x` |
| The conversion rule still did not match | Reviewing the setup instructions showed the rule checks the file name only, not the path | Changed the condition to match the extension |
| Data drive disappeared: kernel log reported "Medium not present" | Loose power lead on the drive | Rebooted the node; the filesystem journal recovered cleanly |
| Nightly backup jobs failed, 27 to 31 December 2026 | The backup drive was full | Fixed with AI assistance: deleted old snapshots and reran the job. The scheduled run on 1 January completed |

## Lessons learned

- The November restore test covered the database. The drive failure showed that files could be recovered too.
- A backup drive needs its own health checks. Mine had read errors that showed up during the restore.
- A nightly job needs a failure alert. Mine does not have one yet.

## Next steps

- Add an alert for failed backup jobs
- Test a restore from the current backup job
- Keep a second backup copy away from the server
- Set a Redis password through a Secret
- Convert the external folder mounts to PersistentVolumes


