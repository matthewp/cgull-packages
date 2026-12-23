# cgull packages

Signed apt, dnf and FreeBSD pkg repositories for the cgull family of
tools, served from <https://pkg.cgull.org>. Add a repository once and your
system's package manager keeps the tools up to date.

Packages here now: [lendle](https://lendle.cgull.org), the borrow checker
for C.

## Using the repositories

### Debian and Ubuntu (apt)

Debian 12 and newer, Ubuntu 22.04 and newer; amd64 and arm64.

```sh
sudo install -d -m 0755 /etc/apt/keyrings
sudo curl -fsSLo /etc/apt/keyrings/cgull.gpg https://pkg.cgull.org/cgull.gpg
sudo curl -fsSLo /etc/apt/sources.list.d/cgull.sources https://pkg.cgull.org/cgull.sources
sudo apt update
sudo apt install lendle
```

`cgull.sources` is:

```
Types: deb
URIs: https://pkg.cgull.org/deb
Suites: stable
Components: main
Signed-By: /etc/apt/keyrings/cgull.gpg
```

### Fedora (dnf)

x86_64 and aarch64.

```sh
sudo curl -fsSLo /etc/yum.repos.d/cgull.repo https://pkg.cgull.org/cgull.repo
sudo dnf install lendle
```

dnf asks you to accept the key the first time. `cgull.repo` is:

```
[cgull]
name=cgull packages
baseurl=https://pkg.cgull.org/rpm/$basearch
enabled=1
gpgcheck=1
repo_gpgcheck=1
gpgkey=https://pkg.cgull.org/cgull.asc
```

### FreeBSD (pkg)

FreeBSD 14 and 15, amd64. As root:

```sh
mkdir -p /usr/local/etc/pkg/repos /usr/local/etc/pkg/keys
fetch -o /usr/local/etc/pkg/keys/cgull.pub https://pkg.cgull.org/freebsd/cgull.pub
fetch -o /usr/local/etc/pkg/repos/cgull.conf https://pkg.cgull.org/freebsd/cgull.conf
pkg update
pkg install lendle
```

`cgull.conf` is:

```
cgull: {
  url: "https://pkg.cgull.org/freebsd/${ABI}",
  mirror_type: "none",
  signature_type: "pubkey",
  pubkey: "/usr/local/etc/pkg/keys/cgull.pub",
  enabled: yes
}
```

Dependencies such as `llvm20` come from the official FreeBSD repository.

### Keys

The apt and dnf repositories are signed with the OpenPGP key

```
cgull packages <matthew@matthewphillips.info>
0D5A 88B5 EEA9 AC16 4F71  CD82 3A52 87F2 AD59 D82C
```

([keys/cgull.asc](keys/cgull.asc); `cgull.gpg` is the same key in binary
form), and the FreeBSD catalogues with the RSA key
[keys/cgull.pub](keys/cgull.pub):

```
-----BEGIN PUBLIC KEY-----
MIICIjANBgkqhkiG9w0BAQEFAAOCAg8AMIICCgKCAgEAs4XuGsaQf7eV0ITpxjXZ
99QyEzV527ZNsjzggg5ci4k3D5Of7pEsFm0JE69BtKRoS/ETuaHOhh+wzIZ4WtSB
v7tAW8sQ0qqjeMtS5pLND5+Pybx8Jv+ekjvQjgQS75VedP6HfF3e39rZX8a2bU7f
IeUOMSDOnbq0fDxhQiIC6k4OlR/nOtmpyKIMSjZij8V3EzaXVW5NtY1SfoMD6etu
gjGhGPK7/fTe7U3kwGweI7QR6qLyi1cKQku5lLYFVzKwPwSlvYTGIYmYsWCM6GPs
BgRHuoNA/Rteaj/UIrHNphHjqKozC4ZtqCuDowiZN5v1310X7FZpIprbVraVEdKk
cQYblsdETRq2Ih5lnYtY4EXtSpaL+iI+ddedXz4nwQ1lbI0k/aZDjil39vMHwIE4
A77eJM/6N9ueaSMmvF8aMxP3QVg4oPnMBEF00Qkq8JyP0TgLJb5azKTDR/eXnd1R
T6XUi0xzZja1i29coSNpPA4pkszGM26j6HQLozhZOOcorMPKVGAnKfXf9XiNXNP7
3MXBJHDTxkUpehWSgOBJXFNDcF9jVfJbETbohG7oUsf73HlpF7IYH9KNODCojYbJ
ryo4tAxINq2q+SfsxDRALy5BCUTRRBqm1J38i7vPpSTsOEQIhtB1UKuHE4Mqfs2g
r39e0EDz+yo58POAb2yHqGECAwEAAQ==
-----END PUBLIC KEY-----
```

## How it works

[`.github/workflows/publish.yaml`](.github/workflows/publish.yaml) reads
`projects/`, downloads each project's release assets, and rebuilds every
index from them:

- **apt**: `deb/pool/main/<l>/<name>/` and one dist, `stable`, component
  `main`, for amd64 and arm64 (`tools/build-apt.sh`, apt-ftparchive).
  `InRelease` and `Release.gpg` are signed, and the indexes are also served
  by hash, so a client never mixes an old index with a new one.
- **dnf**: `rpm/<arch>/` with `repodata/repomd.xml` signed as
  `repomd.xml.asc` (`tools/build-rpm.sh`, createrepo_c). Each RPM is signed
  the first time it's published; after that the published copy is used.
- **FreeBSD**: `freebsd/<ABI>/All/` and each ABI's catalogue, signed by
  `pkg repo` in a FreeBSD VM (`tools/build-freebsd.sh`).

`tools/upload.sh` uploads packages and content-addressed files first
(cached for a year), then the indexes that point at them (cached for five
minutes). Nothing is ever deleted, and a package that's already published
is never replaced: a release that changes a published file fails the run.
The indexes list only each project's current release.

The workflow runs when `main` changes (a project's release pushes its new
tag to its file here), once a day, and by hand (`gh workflow run
publish.yaml`). Runs never overlap. `tools/versions.py` lists what the
live repositories serve, checking the signatures and checksums.

The `publish` environment, limited to `main`, holds the secrets:
`GPG_PRIVATE_KEY`, `FREEBSD_REPO_KEY`, and `R2_ACCESS_KEY_ID`,
`R2_SECRET_ACCESS_KEY`, `R2_ENDPOINT`, `R2_BUCKET` (an R2 token that can
only read and write the `cgull-pkg` bucket).

## Adding a project

1. Make the project's releases carry packages, built from its own release
   archives:
   - `.deb` files for amd64 and/or arm64 (nfpm works well);
   - `.rpm` files for x86_64 and/or aarch64;
   - FreeBSD `.pkg` files, one per FreeBSD major version, each made on that
     version with `pkg create` (pkg records the ABI it runs on);
   - optionally a `SHA256SUMS` covering them, which is checked.

   Lendle's `tools/pkg/` (nfpm.yaml, packages.sh, freebsd.sh) is a model.
2. Add `projects/<name>` with its repository and tag (see
   [projects/README.md](projects/README.md)).
3. Let its release publish: make an SSH key pair, add the public half here
   as a deploy key with write access (named after the project), and put
   the private half in the project's tag-only release environment. Its
   release job then commits the new tag to `projects/<name>` and pushes,
   which runs the publish, and a later job waits until the new version is
   in every index and installs it. Lendle's `.github/workflows/release.yaml`
   (jobs `pkg-publish` and `pkg-check`) shows both.
4. Add the package to the list at the top of this README.

## License

BSD 3-Clause, see [LICENSE](LICENSE).
