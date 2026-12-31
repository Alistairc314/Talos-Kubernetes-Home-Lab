# Talos Kubernetes Home Lab
> Last updated: December 2026

## Objective

A single-node Kubernetes cluster on bare-metal hardware, built on Talos Linux and run as a small production environment: network services, security monitoring, backup and recovery, change control and incident troubleshooting. The lab covers day-to-day IT infrastructure and security operations work: Linux administration, DNS and firewall configuration, log analysis, access control, patching, documentation, and a commit workflow that keeps secrets and private details out of a public repository.

## Environment

| Component  | Detail                                     |
|------------|--------------------------------------------|
| Host       | Lenovo ThinkCentre M710q Tiny              |
| CPU        | Intel Core i5-6400T (4 core, VT-x enabled) |
| RAM        | 16.0 GiB DDR4                               |
| Storage    | 240 GB SSD plus USB-attached data disks    |
| OS         | Talos Linux 1.13.3                         |
| Kubernetes | 1.35.0                                     |
| MetalLB    | 0.14.9 (L2 mode, pool 192.168.1.200-210)   |
| Gateway    | OPNsense firewall (192.168.1.1)            |

## Skills this lab evidences

| Common job requirement                     | What this lab shows                                                                                              |
|--------------------------------------------|------------------------------------------------------------------------------------------------------------------|
| Linux administration and troubleshooting   | Administered Talos Linux through `talosctl`, `kubectl`, pod logs and `talosctl dmesg`, with no shell on the node |
| Networking: TCP/IP, DNS, DHCP, firewalls   | Pi-hole DNS filtering for all clients, host firewall rules (nftables) on Talos, static addressing, ARP behaviour with MetalLB, DHCP reservation for the node at the OPNsense gateway |
| Monitoring and log analysis                | DNS query log review, Kubernetes audit policy, pod and system log analysis to find root causes                   |
| Incident response and root cause analysis  | Diagnosed service outages from symptoms to fix and documented each one (see incidents below)                     |
| Backup, recovery and business continuity   | etcd snapshots, rsync snapshot jobs, a restore test job, and a failing backup drive identified from read errors and taken out of use before any further writes |
| Patching and vulnerability management      | Container images pinned by digest and version, with a reviewed diff before every apply                           |
| Change management and documentation        | One manifest per app with a header block (purpose, revision, Secrets, apply order), backup before change, `kubectl diff` before apply, rollback path |
| Access control and least privilege         | RBAC, namespace separation, PodSecurity labels, read-only mounts, storage that fails closed                      |
| Secrets management                         | Secret templates with placeholder values, gitleaks scanning, a private term check before every commit            |
| Containers and orchestration               | Kubernetes, Docker image builds, declarative manifests, persistent volumes, load balancing                       |
| Scripting and version control              | Git and GitHub, Bash, YAML, pre-commit hooks                                                                     |

## Architecture

~~~
OPNsense gateway (192.168.1.1)
└── ThinkCentre M710q (192.168.1.10)
    ├── Talos Linux 1.13.3
    └── Kubernetes 1.35.0
        ├── MetalLB (L2 mode, pool 192.168.1.200-210)
        ├── pihole     Pi-hole DNS filtering (192.168.1.200)
        ├── immich     Photo library, PostgreSQL, Valkey (192.168.1.205)
        ├── nextcloud  File sync, PostgreSQL, Redis
        └── jellyfin   Media server
~~~

Home network clients use Pi-hole at 192.168.1.200 for DNS. The query log gives a baseline view of DNS traffic across the network, which is where anomalous or malicious domain lookups would show up first.

## Repository layout

~~~
.
├── talos/              Talos machine config patches, volume configs, audit policy
├── apps/
│   ├── pihole/        Pi-hole Deployment and services
│   ├── immich/        Immich, PostgreSQL and Valkey
│   ├── nextcloud/     Nextcloud manifest and custom image Dockerfile
│   ├── jellyfin/      Jellyfin
│   └── backup/        Restore test job
├── secret-templates/   Secret manifests with CHANGEME values (*.example)
├── scripts/            Pre-commit helper scripts
├── .gitleaks.toml
├── .yamllint.yaml
└── .pre-commit-config.yaml
~~~

Live Secrets are never stored here. The files in `secret-templates/` show the shape of each Secret, and the real values are created with `kubectl`.

The Nextcloud manifest uses a generic placeholder for the external library hostPath. The volume is `type: Directory`, so applying the placeholder unchanged stops the pod from starting instead of creating an empty directory.

## Keeping secrets out of the repository

- gitleaks runs as a pre-commit hook, with an allowlist for the CHANGEME templates
- yamllint checks every manifest before commit
- A local hook compares staged changes against a private list of terms kept outside the repository
- `.gitignore` blocks key, certificate, archive and config file types, and any filled-in copy in `secret-templates/`
- Full history was scanned with gitleaks before the restructure, and no secrets were found

## Change management

Every change to a live app follows the same steps:

1. Back up the current object with `kubectl get -o yaml`
2. Review `kubectl diff -f` and read every `image:` line
3. Apply the manifest
4. Check pod status and logs
5. Update the revision number in the manifest header

Selectors are never changed, because they are immutable. Revisions are planned in the manifest header before they are applied, so the intent is documented alongside the config.

## Key configuration decisions

Talos Linux is immutable and API-driven, with no SSH and no interactive shell. All configuration is declarative YAML applied with `talosctl`, which removes persistent remote access and configuration drift.

MetalLB in L2 mode provides `LoadBalancer` services without a cloud provider. A secondary address on the physical interface lets the host kernel accept inbound traffic before nftables forwarding rules apply.

Pi-hole runs with `hostNetwork: true`, `dnsPolicy: ClusterFirstWithHostNet` and `DNSMASQ_LISTENING: all`. Without all three, every query appears to come from the pod gateway (10.244.0.1) and real client IPs are lost.

USB-backed volumes are `hostPath` with `type: Directory` and a `Retain` reclaim policy. If a drive is missing, the pod fails to start, so an application never runs against a blank disk.

## What I did

1. Booted the ThinkCentre from a Talos ISO and applied the control plane config with a disk selector for the SSD
2. Bootstrapped etcd and retrieved the kubeconfig
3. Deployed MetalLB and patched the speaker DaemonSet with `hostNetwork: true`
4. Configured the address pool and L2 advertisement
5. Deployed Pi-hole with a `hostPath` volume and two `LoadBalancer` services sharing one IP
6. Labelled the `pihole` namespace privileged to satisfy PodSecurity admission
7. Applied a Talos firewall patch to open port 53 on the host
8. Pointed network DNS at Pi-hole
9. Deployed Immich, Nextcloud and Jellyfin, each as one reviewed manifest with standard `app.kubernetes.io` labels
10. Moved USB-backed storage to PersistentVolumes of `type: Directory`
11. Enabled a Kubernetes audit policy through a Talos patch
12. Took etcd snapshots and set up rsync snapshot backups with a restore test
13. Pinned container images by digest
14. Added the pre-commit checks above and moved all private configuration out of the repository

## Incidents and troubleshooting

| Symptom | Root cause | Fix |
|---|---|---|
| Pi-hole logged every query from one internal address | Default pod networking masked client source IPs | `hostNetwork: true` with the matching DNS policy |
| DNS unreachable from the network | Talos nftables rules block port 53 by default | Firewall patch applied with `talosctl` |
| `LoadBalancer` services had an IP but no connectivity | MetalLB speaker could not answer ARP requests from the node network | `hostNetwork: true` on the speaker DaemonSet |
| Immich web UI returned a 500 error | The PostgreSQL container had the Valkey image line in the manifest, so Postgres crash-looped (connection refused on 5432 in the server log) | Restored the correct image, then added a rule: `kubectl diff` and a read of every `image:` line before any apply that touches images |
| Backup jobs risked failing silently | The backup drive showed medium read errors | Suspended the jobs, stopped writes to the drive, and planned a replacement drive and a restore-tested re-seed |

## Key findings

- Source IP preservation in Pi-hole needs `hostNetwork: true` at pod level. This was found by comparing query log source IPs with known client addresses.
- Talos Flannel does not enforce NetworkPolicy by default. Isolation currently relies on namespaces and PodSecurity labels.
- A backup that has never been restored is not a backup. The restore test job exists for that reason, and the failing drive was caught from kernel read errors before it was needed.

## Screenshots

<!-- Add screenshot of the Pi-hole query log showing network-wide DNS traffic here -->
<!-- Add screenshot of `kubectl get pods -A` showing all workloads running here -->
<!-- Add screenshot of a passing and a blocked pre-commit run here -->

## Lessons learned

Most of the work was troubleshooting. Each outage started as a symptom, had a cause somewhere other than where it first looked, and ended with a small configuration change. Talos has no shell, so every diagnosis came from `kubectl` output, pod logs and `talosctl dmesg`.

Process prevents more problems than speed fixes them. The Immich outage was a one-line mistake that a diff review would have caught, and the secrets checks cost an afternoon and remove the need to remember what is safe to commit.

## Security+ domains evidenced

| Domain                                 | How this lab covers it                                                              |
|----------------------------------------|-------------------------------------------------------------------------------------|
| Threats, Vulnerabilities & Mitigations | DNS filtering, image pinning, namespace isolation to limit blast radius             |
| Security Architecture                  | Immutable OS, infrastructure as code, least-privilege access, fail-closed storage   |
| Security Operations                    | DNS log monitoring, audit policy, incident troubleshooting, secret scanning         |

## Deployment order

1. Apply the control plane config, then `talosctl bootstrap` and `talosctl kubeconfig`
2. Apply the MetalLB pool: `kubectl apply -f talos/metallb-pool.yaml`
3. Patch the speaker: `kubectl patch daemonset -n metallb-system speaker --patch-file talos/metallb-speaker-patch.yaml`
4. Apply the firewall patch: `talosctl patch mc --patch @talos/port53-patch.yaml`
5. Create each app's Secrets from `secret-templates/`
6. Review and apply: `kubectl diff -f apps/<app>/<app>.yaml`, then `kubectl apply -f apps/<app>/<app>.yaml`

## Next steps

- Enable and test NetworkPolicy enforcement on a scratch namespace
- Finish pinning images by digest
- Replace the failing backup drive and resume restore-tested backups
- Add Prometheus, Grafana and Loki
- Validate manifests in GitHub Actions
