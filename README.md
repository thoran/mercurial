# mercurial

## Description

Wireguard server switcher.

Nothing to do with the version control system of the same name: this is named for the quality of changing quickly and unpredictably, which is what it does with your VPN endpoint.

Given a directory of WireGuard configurations, `mercurial` brings one up at random, and on each switch moves to a different one:

1. Reads the configurations from `~/.config/wireguard`.
2. Picks one at random, never the one already in use.
3. Brings the tunnel up with `wg-quick`, optionally rewriting the `DNS` line first.
4. Remembers which configuration and interface are current, so the next switch knows what to avoid and what to take down.
5. Optionally holds a kill switch, so that while the VPN is meant to be up nothing leaves the machine except through the tunnel, including during a switch.

## Installation

### 0. Have a recent version of Ruby installed

### 1. Via Homebrew

```shell
$ brew tap thoran/tap
$ brew install thoran/tap/mercurial
```

Then, to install wireguard-tools, which supplies `wg-quick`:

```shell
$ mercurial setup
```

which installs Homebrew if it is not there, and wireguard-tools through it. Both are skipped where already present.

## Dependencies

Two gems, vendored by the formula along with ffi and ostruct, which they bring with them:

1. [switches.rb](https://github.com/thoran/switches.rb), for the command line switches.
2. [sys-proctable](https://github.com/djberg96/sys-proctable), to find `wg-quick` processes left stuck.

The formula also installs `lib` and points `RUBYLIB` at it, that being where `MacOS::IfConfig`, `MacOS::VPN` and the rest come from.

## Usage

### Commands

| Command | What it does |
| --- | --- |
| `setup` | Installs wireguard-tools, and Homebrew first where that is missing too |
| `switch [options]` | Brings the VPN up, or moves it to another endpoint where it is already up |
| `up [options]` | An alias for `switch` |
| `down` | Brings the VPN down, where it is up |
| `status` | Says which configuration is running |

With no command, or with one it does not recognise, it prints its usage and exits 1.

### Options

| Option | Takes | What it does |
| --- | --- | --- |
| `-d`, `--dns`, `--dns_servers` | comma-separated servers | Brings the VPN up with these DNS servers instead of the configuration's own |
| `-c`, `--config` | country code, name, partial name, or path | Chooses the endpoint rather than taking one at random |
| `-r`, `--retain`, `--retain_endpoint` | — | Keeps the current endpoint, for changing DNS alone |
| `-f`, `--format` | `json` | Gives `status` as JSON rather than as plain text |
| `-v`, `--verbose` | — | Shows each command run and its output, for `switch`, `up`, and `down` |

### 1. Bring the VPN up, or move it to another endpoint

```shell
$ mercurial switch
$ mercurial up
```

Where the VPN is already up, both take it down first and come back on a different endpoint — different because the configuration in use is excluded from the draw. Keep more than one configuration in `~/.config/wireguard`: where the only one there is the one already up, the draw comes back empty and `File.join` raises a `TypeError` rather than saying so.

Once the VPN is up, it says which endpoint it is on, giving the country, the endpoint, and the configuration's filename. The country is left out where neither the endpoint nor the filename gives one:

```
AU: vpnau10001.vpn.example.com (vpn-1.conf)
```

That is all it prints, unless something fails, when the output of the command which failed is shown. `--verbose` shows the commands which bring the VPN down and up, their output, and what is being cleaned up:

```shell
$ mercurial switch --verbose
```

### 2. Choose the endpoint yourself

```shell
$ mercurial switch --config AU
$ mercurial switch -c AU
$ mercurial switch --config AU.vpn.example.conf
```

A full name is looked for in `~/.config/wireguard`. Anything which does not name a file there is matched against the configurations that are, case insensitively:

1. Two letters are a country code. A configuration's country is read from its endpoint, where the host begins with `vpn`, the country, and then digits, as `vpnau10001.vpn.example.com` does. Where the endpoint has none, it is read from the filename, where that begins with the country, as `AU.conf`, `AU-2.conf`, and `AU.vpn.example.conf` do. So a configuration needs renaming only where its endpoint does not give its country.
2. Anything longer is matched against any part of the filename.

Where several match, one is picked at random, leaving out the one in use. Where the one in use is the only match, it is brought up again. Where none match, it says so and exits 1, leaving the VPN as it was.

A path is accepted and checked for existence, but only its filename is carried forward, and that name is then looked for in `~/.config/wireguard` — so `--config /elsewhere/AU.conf` brings up `~/.config/wireguard/AU.conf`, or fails, rather than the file you named.

### 3. Set the DNS servers

```shell
$ mercurial switch --dns_servers 1.1.1.1,1.0.0.1
$ mercurial switch -d 1.1.1.1,1.0.0.1
```

The VPN is dropped and brought back up on a new endpoint, with the `DNS` line rewritten. The rewrite happens in a copy under `/tmp/wireguard`, mode 0600, so the configuration itself is left alone.

### 4. Change DNS without changing endpoint

```shell
$ mercurial switch --dns_servers 1.1.1.1,1.0.0.1 --retain_endpoint
$ mercurial switch -d 1.1.1.1,1.0.0.1 -r
```

Still a drop and a bring-up, but onto the same configuration as before.

### 5. Ask what is running

```shell
$ mercurial status
$ mercurial status --format json
$ mercurial status -f json
```

Plain text is the default, and gives the same line as a switch ends with, and the configuration's `DNS` line. JSON gives the configuration name, its path, its country, its endpoint, the network interface, and the DNS servers as a list, for something else to read. The country is `null` where neither the endpoint nor the filename gives one. Where nothing is up, plain text says `Not operating.` and JSON gives `{"config":null,"kill_switch":false}`.

### 6. Bring it down

```shell
$ mercurial down
```

It says `The VPN is down.` once it is. Where nothing is up, this does nothing at all, other than releasing the kill switch where it is engaged, when it says `The kill switch is released.`

### 7. Hold traffic to the tunnel with a kill switch

Put this in `~/.config/mercurial/config.yaml`:

```yaml
kill_switch: true
```

With it, `switch` and `up` engage a pf kill switch before taking the old tunnel down, and keep it engaged through the gap until the new one is up, so nothing goes out of the physical interfaces in the meantime. `down` releases it, since bringing the VPN down on purpose is asking for traffic to go out directly. A tunnel which fails, or a switch which stops partway, leaves it engaged: `mercurial down` releases it.

While engaged, outgoing traffic is passed only:

1. on the loopback interface;
2. on the WireGuard interface;
3. as WireGuard's UDP to the endpoint's address and port;
4. to the networks the machine is attached to, link-local addresses, multicast, and broadcast, so the local network, DHCP, and Bonjour keep working, but not DNS on ports 53 or 853, which would otherwise go out through the router.

Everything else going out is dropped. Incoming traffic is left alone.

Every endpoint is resolved, to IPv4, and its address saved, before the kill switch is engaged and again once the new tunnel is up. DNS is blocked while there is no tunnel, so where one has died, `switch` takes the saved address. Where a server has since moved, that tunnel does not work, and everything stays blocked until another `switch`, or `down`. The configuration is brought up with the address in place of the hostname. An endpoint which resolves only to IPv6 cannot be used with the kill switch.

`status` says when the kill switch is engaged, and gives `kill_switch` in its JSON.

## Notes

1. macOS only. The tunnel is brought up and down with `wg-quick`, and the interfaces are read and destroyed with `ifconfig`.
2. `sudo` is wanted throughout, so for unattended running give it `NOPASSWD` entries. Either add them to `/etc/sudoers`, with `visudo`, or put them in a file of their own at `/etc/sudoers.d/mercurial`.

```
thoran    ALL = NOPASSWD: /opt/homebrew/bin/wg-quick *
thoran    ALL = NOPASSWD: /bin/kill
thoran    ALL = NOPASSWD: /bin/rm -f /var/run/wireguard/*
thoran    ALL = NOPASSWD: /usr/bin/pkill
thoran    ALL = NOPASSWD: /sbin/ifconfig
```

With the kill switch, three more, for `pfctl`:

```
thoran    ALL = NOPASSWD: /sbin/pfctl -a com.apple/mercurial *
thoran    ALL = NOPASSWD: /sbin/pfctl -E
thoran    ALL = NOPASSWD: /sbin/pfctl -X *
```

These let the account change pf's rules without a password, which is as much as saying it can switch the firewall off.

3. The first five are all wanted, because a run reaches `sudo` six ways: `wg-quick up` and `wg-quick down` for the tunnel, `rm -f` over `/var/run/wireguard` and `pkill` for `wireguard-go` in the cleanup, `kill -9` for a `wg-quick` left stuck, and `ifconfig <interface> destroy` where an interface survives `wg-quick down`. The cleanup runs ahead of every switch, so entries for `wg-quick` alone leave it stopping for a password partway through.
4. The `wg-quick` path above is Homebrew's on Apple silicon. On Intel it is `/usr/local/bin/wg-quick`, and the script takes whatever `FileUtils.which` finds, so make the entry match `command -v wg-quick`.
5. Check the result with `sudo -l` rather than assuming: the `rm` glob is expanded by the shell before `sudo` sees it, so what that entry matches depends on what is in `/var/run/wireguard` at the time.
6. Which configuration is current is kept in `/tmp/mercurial-*.tmp`, and a lock at `/tmp/mercurial.lock` stops two switches running at once. A lock older than five minutes whose process is gone is treated as stale and removed.
7. A switch first clears away any `wg-quick` process left stuck, any interface left in `/var/run/wireguard`, and any lingering `wireguard-go`. This is deliberate: a half-torn-down tunnel otherwise stops the next one coming up.
8. `mercurial` with no command prints the usage and stops, rather than switching.
9. The kill switch's rules are loaded into the `com.apple/mercurial` anchor, which the `com.apple/*` anchor in macOS's own `/etc/pf.conf` evaluates, so `/etc/pf.conf` is left alone. pf is enabled with a reference token, kept in `/tmp/mercurial-pf.token`, and released on `down`, so anything else which has pf enabled keeps it so. The endpoints' addresses are kept in `/tmp/mercurial-endpoint-addresses.json`, and removed on `down` too.

## Contributing

1. Fork it: `https://github.com/thoran/mercurial/fork`
2. Create your feature branch: `git checkout -b my-new-feature`
3. Commit your changes: `git commit -am 'Add some feature'`
4. Push to the branch: `git push origin my-new-feature`
5. Create a new pull request


## License

MIT
