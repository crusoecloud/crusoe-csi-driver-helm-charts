## v0.10.31

* The `fs` and `ssd` controller Deployments and node DaemonSets now pass the Crusoe IAM service account credentials `CRUSOE_CLIENT_ID`, `CRUSOE_CLIENT_SECRET`, `CRUSOE_TOKEN_URL` and `CRUSOE_AUDIENCE` to the driver, read from the same secret as the access and secret keys. Each key is optional, so a secret that holds only the access and secret keys starts the pods as before. See "Crusoe IAM service account" in the README.
* Bump crusoe-csi-driver to `v0.4.26`, which authenticates with the service account when `CRUSOE_CLIENT_ID` is set and uses the access and secret keys only if the service account is rejected. If the auth server is unreachable, requests fail and the driver asks for a token again after 30 seconds, rather than switching to the access and secret keys. Without `CRUSOE_CLIENT_ID` the driver uses the access and secret keys as before. Earlier driver versions ignore the service account variables.
* `CRUSOE_ACCESS_KEY` and `CRUSOE_SECRET_KEY` are now optional as well. A secret that holds only the service account keys starts the pods, so the access and secret keys can later be removed from the secret without the pods failing with `CreateContainerConfigError`. Remove them only once every `fs` and `ssd` pod runs `v0.4.26` or later: earlier versions need the access and secret keys and fail at startup without them.
* New values `crusoe.secrets.crusoeApiKeys.clientIdPath`, `clientSecretPath`, `tokenUrlPath` and `audiencePath` (defaults `CRUSOE_CLIENT_ID`, `CRUSOE_CLIENT_SECRET`, `CRUSOE_TOKEN_URL`, `CRUSOE_AUDIENCE`) name the secret keys. Setting one to `""` leaves that variable out.

### Upgrade Instructions

* Update repositories: `helm repo update`
* Update chart: `helm upgrade crusoe-csi-driver <repo alias>/crusoe-csi-driver --version 0.10.31 -n crusoe-system --reset-then-reuse-values`
    * `--reset-then-reuse-values` (Helm 3.14 and later) preserves the existing driver configuration (project ID, API keys, NFS settings) without carrying the previous chart's defaults forward. On older Helm, save and re-supply values with `helm get values crusoe-csi-driver -n crusoe-system > values.yaml` (no `--all`) and pass `-f values.yaml`. With `--reuse-values` neither the new variables nor the `v0.4.26` image are applied, because the stored values predate them.
* The `fs` and `ssd` controller pods and node DaemonSet pods restart on upgrade to pick up the new image and environment. Existing NFS mounts and attached persistent disks are unaffected.
* No topology-label changes.

## v0.10.30

* The controller sidecars (`csi-attacher`, `csi-provisioner`, `csi-resizer`) now wait up to 6 minutes for each driver call, set with `--timeout`. They used to use their built-in defaults (15 seconds for the attacher, 10 seconds for the provisioner and the resizer), while the driver waits up to 5 minutes for the Crusoe API operation behind each call. When an operation took longer than the sidecar's timeout, the sidecar cancelled the call, and the PVC showed `DeadlineExceeded` instead of the reason the operation failed, or kept retrying a create that was still running.
* New values `controller.attacher.timeout`, `controller.provisioner.timeout` and `controller.resizer.timeout` (default `"6m"`). Keep them above 5 minutes. Setting one to `""` removes the flag, so that sidecar uses its built-in default again.
* Bump crusoe-csi-driver to `v0.4.24`. When its 5-minute wait runs out, the driver now reports the operation as still in progress (`DeadlineExceeded`), with the last status read error if reads were failing, instead of a generic error. A failed status read no longer fails the call: the driver retries it, backing off up to 15 seconds between reads.
* Also includes `v0.4.22`, which names the right RPC in the `fs` `NodeExpandVolume` error, and `v0.4.23`, which changed only the driver repository's CI.

### Upgrade Instructions

* Update repositories: `helm repo update`
* Update chart: `helm upgrade crusoe-csi-driver <repo alias>/crusoe-csi-driver --version 0.10.30 -n crusoe-system --reset-then-reuse-values`
    * `--reset-then-reuse-values` (Helm 3.14 and later) preserves the existing driver configuration (project ID, API keys, NFS settings) without carrying the previous chart's defaults forward. On older Helm, save and re-supply values with `helm get values crusoe-csi-driver -n crusoe-system > values.yaml` (no `--all`) and pass `-f values.yaml`. With `--reuse-values` neither the new timeouts nor the `v0.4.24` image are applied, because the stored values predate them.
* The `fs` and `ssd` controller pods and node DaemonSet pods restart on upgrade to pick up the new image. Existing NFS mounts and attached persistent disks are unaffected.
* No topology-label changes.

## v0.10.29

* New optional values `csi.ssd.image` and `csi.fs.image` (`registry`, `repository`, `tag`) set the `crusoe-csi-driver` image for one driver type. A value set there applies to that type's node DaemonSet and controller Deployment, so the `ssd` and `fs` drivers can be upgraded or held back separately. Each field left empty falls back to `node.crusoeCsiDriver.image` or `controller.crusoeCsiDriver.image`, and `global.imageRegistry` still takes precedence over a per-type `registry`. See "Driver image per type" in the README.
* All new values default to empty, so the chart renders the same pods as v0.10.28.
* No driver image change (`appVersion` stays `v0.4.21`).

### Upgrade Instructions

* Update repositories: `helm repo update`
* Update chart: `helm upgrade crusoe-csi-driver <repo alias>/crusoe-csi-driver --version 0.10.29 -n crusoe-system --reset-then-reuse-values`
    * `--reset-then-reuse-values` (Helm 3.14 and later) preserves the existing driver configuration (project ID, API keys, NFS settings) without carrying the previous chart's defaults forward. On older Helm, save and re-supply values with `helm get values crusoe-csi-driver -n crusoe-system > values.yaml` (no `--all`) and pass `-f values.yaml`.
* No pods restart on upgrade.
* No topology-label changes.

## v0.10.28

* The `fs` node plugin now starts `rpc-statd` on each node and keeps it running (CRUSOE-120930). NFSv3 locks need statd, and on Ubuntu `mount.nfs` normally starts it, but the node plugin mounts from its own image, which has no `mount.nfs`. On nodes where statd had died, locks failed with `ENOLCK` ("No locks available"). On nodes that never had statd, the first lock (Ubuntu 22.04) or the first mount (Ubuntu 24.04) per NFS server stalled for about 60 seconds, and statd never recorded the server, so locks were not recovered after a reboot.
* The NFS prerequisites init container adds a systemd drop-in, `/etc/systemd/system/rpc-statd.service.d/50-crusoe-csi.conf`, that restarts statd if it exits, and adds statd to `multi-user.target` so it starts at boot. If `rpc-statd.service` is missing, the init container fails and asks for `nfs-common` in the node image rather than installing it, so it needs no internet access. The current CMK worker images (Ubuntu 22.04 and 24.04) include it. The init container fails if statd does not register with rpcbind.
* The init container pins statd to port 662 in `/etc/nfs.conf.d/50-crusoe-csi.conf`. statd listens on every address, and without a fixed port it picks a random one on each start, so no firewall rule could cover it. 662 sits below the kernel NFS client's reserved source ports (665-1023), the Kubernetes NodePort range (30000-32767) and the kernel's ephemeral port range (32768-60999). `/etc/nfs.conf` is left alone. The init container restarts statd when the file changes, or when statd is not registered with rpcbind on 662. A restart keeps the locks the node holds. If another process holds port 662, the init container fails, names that process in its error, and the node plugin does not start on that node until the port is free.
* The init container's rpcbind check now starts a stopped rpcbind. It used to look for the substring "active", which "inactive" also contains.
* New values `csi.fs.nfsLockServices.enabled` (default `true`) and `csi.fs.nfsLockServices.statdPort` (default `662`). Setting `enabled` to `false` skips the statd setup and removes the files the init container wrote, but leaves a running statd alone. Use it only on clusters where every NFS mount uses the `nolock` mount option. Without statd, NFSv3 locks fail or hang, and on Ubuntu 24.04 nodes the first mount of each NFS server stalls for about 60 seconds. `statdPort` moves statd off 662 if something else on the node needs that port. It must be between 1 and 29999 and not 111.
* On a fresh install, the init container now marks the VAST NFS driver install done before it sets up statd. A statd failure fails the pod, and the retry redoes only the statd setup, not the udev rule and network interface tuning.
* The read-ahead udev rule check now looks for the file the script writes (`95-nfs-readahead.rules`). It used to look for `99-nfs.rules`, so every fresh install rewrote the rule and appended another `[nfsrahead]` section to `/etc/nfs.conf`. The append now also skips when the section is already there.
* The init container now fails when its setup script fails. The script's exit code used to be lost in a pipe to `tee`, so a failed VAST NFS driver install or check still let the node plugin start. A failure now shows as `Init:CrashLoopBackOff` on that node and retries until it succeeds. Existing mounts on the node keep working in the meantime.

### Upgrade Instructions

* Update repositories: `helm repo update`
* Update chart: `helm upgrade crusoe-csi-driver <repo alias>/crusoe-csi-driver --version 0.10.28 -n crusoe-system --reset-then-reuse-values`
    * `--reset-then-reuse-values` (Helm 3.14 and later) preserves the existing driver configuration (project ID, API keys, NFS settings) without carrying the previous chart's defaults forward. On older Helm, save and re-supply values with `helm get values crusoe-csi-driver -n crusoe-system > values.yaml` (no `--all`) and pass `-f values.yaml`.
* The `fs` node DaemonSet pods restart on upgrade, and existing nodes get statd on that restart. A statd that is already running restarts once to move to port 662. The `ssd` pods do not restart. Existing NFS mounts are unaffected.
* No topology-label changes.

## v0.10.27

* Bump crusoe-csi-driver to `v0.4.21`, which stops the driver trusting the compromised eMudhra root CA (INC-791). Earlier images trust `emSign ECC Root CA - G3`, so anyone able to intercept the driver's HTTPS calls to the Crusoe API could present a certificate that chains to it. The image moves from Alpine 3.20 to Alpine 3.23.7, whose CA bundle (`ca-certificates-bundle-20261020-r0`) drops the compromised roots, and the driver is built with Go 1.26.10, which rejects them even when a CA bundle still carries them.
* The image's filesystem tools move to e2fsprogs 1.47.3, `blkid` 2.41.6 and xfsprogs 6.17.0. New ext4 and xfs volumes are formatted with the same features as before, and existing volumes are unaffected.
* Also includes `v0.4.20`, which changed only the driver repository's CI.

### Upgrade Instructions

* Update repositories: `helm repo update`
* Update chart: `helm upgrade crusoe-csi-driver <repo alias>/crusoe-csi-driver --version 0.10.27 -n crusoe-system --reset-then-reuse-values`
    * `--reset-then-reuse-values` (Helm 3.14 and later) preserves the existing driver configuration (project ID, API keys, NFS settings) without carrying the previous chart's defaults forward. On older Helm, save and re-supply values with `helm get values crusoe-csi-driver -n crusoe-system > values.yaml` (no `--all`) and pass `-f values.yaml`.
* The `ssd` and `fs` node DaemonSet pods restart on upgrade to pick up the new image. Existing NFS mounts and attached persistent disks are unaffected.
* No topology-label changes.

## v0.10.26

* Remove the `crusoe.nfs.ip` value. The chart passed it to the node containers as `NFS_IP`, which no driver version reads, so it never had any effect. Nodes have always used the driver's built-in NFS host, and still do.
* No behaviour change. A values file that still sets `crusoe.nfs.ip` keeps working: Helm ignores the key, as the driver did before.
* No driver image change (`appVersion` stays `v0.4.19`).

### Upgrade Instructions

* Update repositories: `helm repo update`
* Update chart: `helm upgrade crusoe-csi-driver <repo alias>/crusoe-csi-driver --version 0.10.26 -n crusoe-system --reset-then-reuse-values`
    * `--reset-then-reuse-values` (Helm 3.14 and later) preserves the existing driver configuration (project ID, API keys, NFS settings) without carrying the previous chart's defaults forward. On older Helm, save and re-supply values with `helm get values crusoe-csi-driver -n crusoe-system > values.yaml` (no `--all`) and pass `-f values.yaml`.
* The `ssd` and `fs` node DaemonSet pods restart on upgrade because their environment changes. Existing NFS mounts and attached persistent disks are unaffected.
* No topology-label changes.

## v0.10.25

* Bump crusoe-csi-driver to `v0.4.19`. The `ssd` driver now allows 15 persistent disk volumes per node, up from 14. A VM takes 16 persistent disks including its boot disk, which leaves 15 for volumes, and the driver had subtracted the boot disk twice. Before this change, a pod that needed a 15th `ssd` volume on a node stayed `Pending` with `node(s) exceed max volume count`, even though the node had room for it.
* Also includes dependency updates that clear reported CVEs, and a new `fs` node flag, `--nfs-target-override`, which is unset by default and not exposed in chart values. While it is unset, `fs` mounts behave as before.

### Upgrade Instructions

* Update repositories: `helm repo update`
* Update chart: `helm upgrade crusoe-csi-driver <repo alias>/crusoe-csi-driver --version 0.10.25 -n crusoe-system --reset-then-reuse-values`
    * `--reset-then-reuse-values` (Helm 3.14 and later) preserves the existing driver configuration (project ID, API keys, NFS settings) without carrying the previous chart's defaults forward. On older Helm, save and re-supply values with `helm get values crusoe-csi-driver -n crusoe-system > values.yaml` (no `--all`) and pass `-f values.yaml`.
* The `ssd` and `fs` node DaemonSet pods restart on upgrade to pick up the new image. Existing NFS mounts and attached persistent disks are unaffected.
* Existing nodes take the new limit of 15 when their `ssd` node pod restarts during the upgrade, so no node recreation is needed. To check a node: `kubectl get csinode <node> -o jsonpath='{.spec.drivers[?(@.name=="ssd.csi.crusoe.ai")].allocatable.count}'`
* No topology-label changes.

## v0.10.24

* Fix the `fs` node init container erroring on Ubuntu 24.04 worker nodes. The init container checks whether a working VAST NFS driver is already present before installing one. On 24.04 (kernel 6.8) the driver's kernel module is compressed on disk and the driver ships under a different package name than on 22.04, so the earlier check did not recognise the driver that was already installed. It then tried to build and install an older driver over the newer one and failed, leaving the init container in an error state on an otherwise healthy node. The check now uses `vastnfs-ctl status`, which reports a working driver regardless of how it was installed or what its module file is named, so an already-present driver is detected and installation is skipped. Ubuntu 22.04 worker nodes already passed this check and are unaffected.
* The `fs` node DaemonSet now restarts on chart upgrade when the init script changes, so the fix is applied without waiting for an unrelated restart. Existing NFS mounts live in the kernel and are unaffected; only the init container re-runs.
* No driver image change (`appVersion` stays `v0.4.13`). The `ssd` driver is unaffected.

### Upgrade Instructions

* Update repositories: `helm repo update`
* Update chart: `helm upgrade crusoe-csi-driver <repo alias>/crusoe-csi-driver --version 0.10.24 -n crusoe-system --reset-then-reuse-values`
    * `--reset-then-reuse-values` (Helm 3.14 and later) preserves the existing driver configuration (project ID, API keys, NFS settings) without carrying the previous chart's defaults forward. On older Helm, save and re-supply values with `helm get values crusoe-csi-driver -n crusoe-system > values.yaml` (no `--all`) and pass `-f values.yaml`.
* The `fs` node DaemonSet pods restart on upgrade to re-run the init container. Existing NFS mounts are unaffected.

## v0.10.23

* Bump crusoe-csi-driver to `v0.4.13`. The `fs` driver now serialises `NodePublishVolume` and `NodeUnpublishVolume` per target path. Previously, when an NFS mount ran past kubelet's 2 minute deadline, kubelet re-drove the mount for the same pod while the first attempt was still running. Both attempts passed the already-mounted check and both mounted, the second failed with `EBUSY`, and the teardown that followed removed the mount the first attempt had just completed successfully. The pod stayed in `ContainerCreating` even though a working mount had existed moments earlier. A duplicate call for a target already in flight now returns `Aborted` straight away, so the completed mount survives and the next kubelet retry finds it and starts the pod.
* **This does not make slow mounts faster.** It stops a slow mount from also destroying a completed one. If your mounts are timing out, they will still time out; they will no longer discard a mount that succeeded.
* One behaviour change to be aware of: while a publish is still running for a target, an unpublish for that same target is refused until it finishes. A pod deleted during a stalled mount therefore stays in `Terminating` a little longer than before.
* No change to the `ssd` driver.

### Upgrade Instructions

* Update repositories: `helm repo update`
* Update chart: `helm upgrade crusoe-csi-driver <repo alias>/crusoe-csi-driver --version 0.10.23 -n crusoe-system --reset-then-reuse-values`
    * `--reset-then-reuse-values` (Helm 3.14 and later) preserves the existing driver configuration (project ID, API keys, NFS settings) without carrying the previous chart's defaults forward. On older Helm, save and re-supply values with `helm get values crusoe-csi-driver -n crusoe-system > values.yaml` (no `--all`) and pass `-f values.yaml`.
* The `fs` node DaemonSet pods restart on upgrade to pick up the new image. Existing NFS mounts live in the kernel and are unaffected, so only new mounts use the updated path.
* No topology-label changes, so this is a safe in-place upgrade with no node recreation required.

## v0.10.22

* The chart can now create the StorageClasses for you, instead of leaving them as example YAML to apply by hand. Two classes are available: `crusoe-ssd` (`ssd.csi.crusoe.ai`, ReadWriteOnce, block or filesystem) and `crusoe-fs` (`fs.csi.crusoe.ai`, ReadWriteOnce and ReadWriteMany). Either can be annotated as the cluster default, so a PersistentVolumeClaim that omits `storageClassName` binds instead of staying `Pending`.
* **Both classes are off by default, so this upgrade creates nothing and changes nothing.** If you already manage your own StorageClasses, or your automation creates them after installing this chart, an upgrade to `0.10.22` leaves that untouched. Opt in when you are ready.
* No driver image change (`appVersion` stays `v0.4.12`).

### Enabling the StorageClasses

```shell
helm upgrade crusoe-csi-driver <repo alias>/crusoe-csi-driver --version 0.10.22 -n crusoe-system \
  --reset-then-reuse-values \
  --set storageClasses.ssd.enabled=true \
  --set storageClasses.fs.enabled=true \
  --set storageClasses.fs.isDefault=true
```

* Use `--reset-then-reuse-values` (Helm 3.14 and later), not `--reuse-values`. Both keep the values your release was installed with, and a bare `helm upgrade` would drop them, so one of the two is needed. The difference is that `--reuse-values` also carries the *previous chart's* defaults forward, so any default that changed in the new chart never takes effect. On Helm older than 3.14, save and re-supply the values instead:

    ```shell
    helm get values crusoe-csi-driver -n crusoe-system > values.yaml   # no --all
    helm upgrade crusoe-csi-driver <repo alias>/crusoe-csi-driver --version 0.10.22 -n crusoe-system \
      -f values.yaml --set storageClasses.fs.enabled=true --set storageClasses.fs.isDefault=true
    ```

* Set `isDefault` on at most one class. Kubernetes tolerates more than one default, but which one wins is not worth relying on. If your cluster already has a default StorageClass from another provisioner, adding a second one can change where existing PVCs provision.
* The class names are configurable via `storageClasses.<type>.name`. They deliberately differ from the names in `examples/` (`crusoe-csi-driver-ssd-sc`, `crusoe-csi-driver-fs-sc`) so that enabling them does not collide with an example you applied by hand. Helm will not adopt an object it does not own, so if a class of the same name already exists outside the release, either rename via values or delete the existing object first.
* `crusoe-fs` provisions shared filesystems at a **1 TiB minimum, in whole-terabyte increments**. A PVC that asks for less, or for a size that is not a whole number of TiB, is rejected. Use `crusoe-ssd` for smaller volumes. Bear this in mind before making `crusoe-fs` the cluster default: every PVC that omits `storageClassName` then has to satisfy that constraint.
* Most StorageClass fields are immutable once created. To change `reclaimPolicy`, `volumeBindingMode`, or `parameters` later, delete the class and let the next upgrade recreate it. PersistentVolumes already provisioned keep the settings they were created with.
* No StorageClass `parameters` are supported yet. The key exists for forward compatibility.

### Upgrade Instructions

* Update repositories: `helm repo update`
* Update chart: `helm upgrade crusoe-csi-driver <repo alias>/crusoe-csi-driver --version 0.10.22 -n crusoe-system --reset-then-reuse-values`
    * `--reset-then-reuse-values` preserves the existing driver configuration (project ID, API keys, NFS settings) while still picking up changed chart defaults. See the note above on why `--reuse-values` is the wrong flag.
* No pods restart and no workloads are affected. Without the `--set` flags above, the rendered output is identical to `0.10.21`.

## v0.10.21

* Bump crusoe-csi-driver to `v0.4.12`. The `fs` driver can now resolve the NFS storage endpoint to explicit IPs in userspace and hand them to the mount, instead of relying on in-kernel DNS resolution while the mount is in progress. This removes a class of intermittent NFS mount failures caused by name resolution in the mount path. The behavior is gated by a server-side, per-project flag and is **off by default**, so this upgrade is a no-op until the flag is enabled for a project.

### Upgrade Instructions

* Update repositories: `helm repo update`
* Update chart: `helm upgrade crusoe-csi-driver <repo alias>/crusoe-csi-driver --version 0.10.21 -n crusoe-system --reset-then-reuse-values`
    * `--reset-then-reuse-values` (Helm 3.14+) preserves the existing driver configuration
      (project ID, API keys, NFS settings) while still picking up chart defaults that changed.
      `--reuse-values` carries the previous chart's defaults forward instead, so the new image
      tag never lands and the pods keep running the old driver.
* The `fs` node DaemonSet pods restart on upgrade to pick up the new image. Existing NFS mounts live in the kernel and are unaffected; only new mounts use the updated path.
* No topology-label changes — safe in-place upgrade; no node recreation required.

## v0.10.20

* The `fs` node DaemonSet now resolves DNS via the node's resolver (`dnsPolicy: Default`) instead of the in-cluster DNS service. The driver resolves only external names (the storage endpoint and the API endpoint) and does not require in-cluster DNS, so this keeps NFS name resolution on the node's own DNS path. Controlled by `node.fs.dns.useNodeResolver` (default `true`).

### Upgrade Instructions

* Update repositories: `helm repo update`
* Update chart: `helm upgrade crusoe-csi-driver <repo alias>/crusoe-csi-driver --version 0.10.20 -n crusoe-system --reset-then-reuse-values`
    * `--reset-then-reuse-values` (Helm 3.14+) preserves the existing driver configuration
      (project ID, API keys, NFS settings) while still picking up chart defaults that changed.
      `--reuse-values` carries the previous chart's defaults forward instead, so the new image
      tag never lands and the pods keep running the old driver.
* The `fs` node DaemonSet pods restart on upgrade to pick up the new DNS policy. Existing NFS mounts live in the kernel and are unaffected; only new mounts use the updated resolution path.
* To opt out and keep using the in-cluster DNS service, set `node.fs.dns.useNodeResolver=false`.

## v0.10.19

* Lowered the `csi-liveness-probe` sidecar log verbosity from `--v=5` to `--v=2` on both the node DaemonSet and the controller Deployment. At `--v=5` the liveness probe logged every health-check round-trip — and because the kubelet liveness/readiness probes hit it on a 2-second period, this produced a very high, continuous volume of routine `"Health check succeeded"` / gRPC-trace lines with no diagnostic value. At `--v=2` successful probes are silent while probe **failures are still logged**. The `/healthz` health-checking behavior and the Prometheus `/metrics` endpoint are unchanged. The other CSI sidecars (`csi-node-driver-registrar`, `csi-attacher`, `csi-provisioner`, `csi-resizer`) intentionally remain at `--v=5`. No driver image change (`appVersion` unchanged).

### Upgrade Instructions

* Update repositories: `helm repo update`
* Update chart: `helm upgrade crusoe-csi-driver <repo alias>/crusoe-csi-driver --version 0.10.19 -n crusoe-system --reset-then-reuse-values`
    * `--reset-then-reuse-values` (Helm 3.14+) preserves the existing driver configuration
      (project ID, API keys, NFS settings) while still picking up chart defaults that changed.
      `--reuse-values` carries the previous chart's defaults forward instead, so the new image
      tag never lands and the pods keep running the old driver.
* Safe in-place upgrade — this only lowers sidecar log verbosity. Pods roll normally; there are no topology-label changes and no node recreation required.

## v0.10.18

* Shared filesystems are now supported on **all instance types and slice sizes**, including every L40s slice size (previously limited to full-node slices on GPU instance types). Ships crusoe-csi-driver `v0.4.11`.

### Upgrade Instructions

* Update repositories: `helm repo update`
* Update chart: `helm upgrade crusoe-csi-driver <repo alias>/crusoe-csi-driver --version 0.10.18 -n crusoe-system --reset-then-reuse-values`
    * `--reset-then-reuse-values` (Helm 3.14+) preserves the existing driver configuration
      (project ID, API keys, NFS settings) while still picking up chart defaults that changed.
      `--reuse-values` carries the previous chart's defaults forward instead, so the new image
      tag never lands and the pods keep running the old driver.
* **Existing GPU nodes — action required:** this release changes the node topology label `fs.csi.crusoe.ai/supports-shared-disks` to `true` on affected instance types. CSI topology labels are **immutable** once written, so on any node that previously reported `false` the `node-driver-registrar` container will `CrashLoopBackOff` with a `detected topology value collision` error until the stale label is cleared. Resolve per affected node by **either**:
    * recreating the node / node pool — a fresh node registers the correct value cleanly (no manual step), **or**
    * patching the label in place: `kubectl label node <node> fs.csi.crusoe.ai/supports-shared-disks=true --overwrite`
    * Newly-created clusters and nodes are not affected.

## v0.10.12

* Added `NodeGetVolumeStats` support to the CSI driver.
    * The driver now reports filesystem volume usage (bytes and inodes) via `NodeGetVolumeStats`, enabling kubelet to populate volume statistics Prometheus metrics (`kubelet_volume_stats_*`).
    * Block volumes return a healthy `VolumeCondition` with no usage data.
    * The `GET_VOLUME_STATS` node capability is now advertised.
* This resolves an issue where volume metrics were unavailable, preventing monitoring and alerting on disk usage conditions.

### Upgrade Instructions

* To update the chart in the `crusoe-system` namespace:
    * Update repositories: `helm repo update`
    * Update chart: `helm upgrade crusoe-csi-driver <repo alias>/crusoe-csi-driver --version v0.10.12 -n crusoe-system`

## v0.10.4
* Fixed a bug where read-only mounts of shared volumes could fail on virtiofs due to the `noload` mount option being passed.

### Upgrade Caveats

* These instructions are applicable for upgrades from any version prior to v0.10.4 to v0.10.4.
* CSI node pods will restart with the updated driver.
* Existing volumes and mounts will not be affected by the upgrade.

### Upgrade Instructions

* To update the chart in the `crusoe-system` namespace:
    * Update repositories: `helm repo update`
    * Update chart: `helm upgrade crusoe-csi-driver <repo alias>/crusoe-csi-driver --version v0.10.4 -n crusoe-system`

## v0.10.3

* Enhanced NFS driver checks to detect and automatically fix broken installations.
    * CSI init container now validates NFS driver functionality before mounting volumes.
* Health checks run on every pod restart to ensure NFS reliability.

### Upgrade Caveats

* These instructions are applicable for upgrades from any version prior to v0.10.3 to v0.10.3.
    * If upgrading from a version prior to v0.7.0, please follow the upgrade instructions for v0.7.0 first.
* CSI node pods will restart with the updated init container script.
* Existing volumes and mounts will not be affected by the upgrade.
* Nodes with broken NFS installations will automatically remediate on pod restart.

### Upgrade Instructions

* To update the chart in the `crusoe-system` namespace:
    * Update repositories: `helm repo update`
    * Update chart: `helm upgrade crusoe-csi-driver <repo alias>/crusoe-csi-driver --version v0.10.3 -n crusoe-system`

## v0.10.2

* Added support for NFS driver pre-installed in worker images for faster node startup.
    * CSI init container automatically detects pre-installed NFS drivers and skips redundant installation.
    * Significantly reduces node initialization time when using NFS-enabled worker images.

### Upgrade Caveats

* These instructions are applicable for upgrades from any version prior to v0.10.2 to v0.10.2.
    * If upgrading from a version prior to v0.7.0, please follow the upgrade instructions for v0.7.0 first.
* Volume creation, attachment, detachment, and deletion may be momentarily delayed while the Crusoe CSI Driver is being updated.
* Existing volumes managed by CSI will not be deleted or modified by the upgrade.
* Volumes already successfully mounted by pods will not be affected by the upgrade.

### Upgrade Instructions

* To update the chart in the `crusoe-system` namespace:
    * Update repositories: `helm repo update`
    * Update chart: `helm upgrade crusoe-csi-driver <repo alias>/crusoe-csi-driver --version v0.10.2 -n crusoe-system`

## v0.10.0

* NFS mounting support has been enabled for the `fs` driver.
    * If NFS support is enabled for the Crusoe project, shared volumes will be mounted using NFS instead of virtiofs by default.
        * Existing shared volumes that use virtiofs will continue to function.
    * If NFS support is not enabled for the Crusoe project, shared volumes will continue to mount using virtiofs.

### Upgrade Caveats

* These instructions are applicable for upgrades from any version prior to v0.10.0 to v0.10.0.
    * If upgrading from a version prior to v0.7.0, please follow the upgrade instructions for v0.7.0 first.
* Volume creation, attachment, detachment, and deletion may be momentarily delayed while the Crusoe CSI Driver is being updated.
* Existing volumes managed by CSI will not be deleted or modified by the upgrade
    * However, they will mount using NFS if NFS support is enabled for the Crusoe project.
* Volumes already successfully mounted by pods will not be affected by the upgrade

### Upgrade Instructions

* To update the chart in the `crusoe-csi-driver` namespace:
    * Update repositories: `helm repo update`
    * Update chart: `helm upgrade <chart alias> <repo alias>/crusoe-csi-driver --version v0.10.0 -n crusoe-csi-driver`


## v0.9.0

* Fixes an issue where brief storage disruptions could prevent volumes from being mounted.

### Upgrade Caveats

* These instructions are applicable for upgrades from any version prior to v0.9.0 to v0.9.0.
  * If upgrading from a version prior to v0.7.0, please follow the upgrade instructions for v0.7.0 first.
* Volume creation, attachment, detachment, and deletion may be momentarily delayed while the Crusoe CSI Driver is being updated.
* Existing volumes managed by CSI will not be deleted or modified by the upgrade
* Volumes already successfully mounted by pods will not be affected by the upgrade

### Upgrade Instructions

* To update the chart in the `crusoe-csi-driver` namespace:
  * Update repositories: `helm repo update`
  * Update chart: `helm upgrade <chart alias> <repo alias>/crusoe-csi-driver --version v0.9.0 -n crusoe-csi-driver`

## v0.8.0

* Fixed an issue where the CSI driver could get stuck in a retry loop when mounting a volume to a directory that already had a volume mounted to it.

### Breaking Changes

* N/A

### Upgrade Caveats

* These instructions are applicable for upgrades from any version prior to v0.8.0 to v0.8.0.
* Volume creation, attachment, detachment, and deletion may be momentarily delayed while the Crusoe CSI Driver is being updated.
* Existing volumes managed by CSI will not be deleted or modified by the upgrade
* Volumes already successfully mounted by pods will not be disrupted by the upgrade

### Upgrade Instructions

* To update the chart in the `crusoe-csi-driver` namespace:
  * Update repositories: `helm repo update`
  * Update chart: `helm upgrade <chart alias> <repo alias>/crusoe-csi-driver --version v0.8.0 -n crusoe-csi-driver`

## v0.7.0

### Breaking Changes

* The default `crusoe.secrets.crusoeApiKeys.accessKeyPath` and `crusoe.secrets.crusoeApiKeys.secretKeyPath` have changed to `CRUSOE_ACCESS_KEY` and `CRUSOE_SECRET_KEY` respectively.
  * Users who wish to maintain the old behavior should explicitly set both `crusoe.secrets.crusoeApiKeys.accessKeyPath` and `crusoe.secrets.crusoeApiKeys.secretKeyPath` to `CRUSOE_CSI_ACCESS_KEY` and `CRUSOE_CSI_SECRET_KEY` respectively in a custom `values.yaml`.


### Upgrade Caveats

* These instructions are applicable for upgrades from any version prior to v0.7.0 to v0.7.0.
* Volume creation, attachment, detachment, and deletion may be momentarily delayed while the Crusoe CSI Driver is being updated.
* Existing volumes managed by CSI will not be deleted or modified by the upgrade
* Volumes already successfully mounted by pods will not be disrupted by the upgrade

### Upgrade Instructions

* To update the chart in the `crusoe-csi-driver` namespace:
  * Update repositories: `helm repo update`
  * Update chart: `helm upgrade <chart alias> <repo alias>/crusoe-csi-driver --version v0.7.0 -n crusoe-csi-driver`