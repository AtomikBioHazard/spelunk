# spelunk

Full-text search inside your documents, from the Super key on Pop!_OS / COSMIC.

Press Super, type `in:` and some words, and spelunk lists the documents whose *contents* contain
them, with a snippet of the matching text. Press Enter to open one. It is a launcher plugin for
[pop-launcher](https://github.com/pop-os/launcher) on top of [Recoll](https://www.recoll.org/), which
does the indexing and searching.

## Requirements

Pop!_OS 24.04 LTS with the COSMIC desktop (Wayland). That is the only setup it has been tested on.
The package pulls in its dependencies (`pop-launcher`, `recoll`, `python3-recoll`, `python3` and
`xdg-utils`) by itself.

## Install

1. Download `spelunk_<version>_all.deb` and `SHA256SUMS` from the
   [latest release](https://github.com/AtomikBioHazard/spelunk/releases/latest).
2. Check the download: `sha256sum --check --ignore-missing SHA256SUMS` must print `OK`.
3. Install it: `sudo apt install ./spelunk_*_all.deb`
4. As your normal user, never as root: `spelunk-setup`
5. Restart the launcher once: `pkill -x cosmic-launcher; pkill -x pop-launcher`

The first index of a large home directory takes a while. It runs in the background, and searches
work on whatever is indexed so far.

## Use it

Press Super and type `in:` followed by what you are looking for, for example `in: invoice 2024`.
You get up to 8 documents with their file name and a snippet of the matching text. Enter opens the
selected one in its default application. Queries shorter than two characters return nothing.

The words are Recoll search terms:

| You type | It finds |
|---|---|
| `in: brown lazy` | documents containing both words |
| `in: "brown fox"` | the exact phrase |
| `in: fox OR cat` | either word |
| `in: invoice -draft` | `invoice` without `draft` |
| `in: filename:report.txt` | a file by name |

Which file types can be searched depends on Recoll and the helper programs installed for it; see the
[Recoll manual](https://www.recoll.org/usermanual/) for the list.

## What `spelunk-setup` does

It prepares your account, once:

- installs a Recoll configuration, **only if you have no Recoll settings yet**: an existing
  configuration is never overwritten;
- makes `~/.recoll` private to your user (mode 700);
- starts the real-time indexer with your desktop session, and starts it now, logging to
  `~/.local/state/spelunk/indexer.log`;
- warns about anything in an existing configuration that weakens the points above.

Options: `--no-autostart`, `--no-indexer`, `--help`. Running it again changes nothing that is already
set up. See also `man spelunk-setup`.

## What is indexed

Your whole home directory, including external drives under `/media`, minus:

- hidden files and directories (`.*`);
- `Trash`, `build`, `dist`, `node_modules` and `venv` directories;
- files that usually hold secrets: `*.env`, `*.pem`, `*.key`, `*.p12`, `*.pfx`, `*.gpg`, `*.asc`,
  `*.kdbx`, `id_rsa`, `id_ed25519` and `id_ecdsa`.

The installed template, `/usr/lib/spelunk/data/recoll.conf.template`, is the reference. To change
what is indexed, edit `~/.recoll/recoll.conf` and rebuild the index (see below).

## Security

Recoll keeps the extracted text of every indexed document in `~/.recoll/xapiandb`, and spelunk shows
matching snippets in the launcher. Anything indexed can therefore appear on screen (screen sharing,
shoulder surfing) and can be read from the index itself.

- Keep the exclusions above. Tested against a real index, stock Recoll indexes `.env` files, `.asc`
  files, KeePass files and extensionless private keys such as `id_rsa`, plus everything inside
  hidden directories.
- Exclusions match **file names only**: a private key saved as `backup_key` is still indexed. Keep
  secrets out of the directories that are indexed.
- Keep the index private: `~/.recoll` must stay mode 700 (`spelunk-setup` sets it).
- After changing exclusions, rebuild the index so that secrets it already holds are purged. While
  the real-time indexer runs, `recollindex -z` fails with "Can't become exclusive indexer", so stop
  it first. The rebuild can take a long time on a large home directory:

  ```bash
  pkill -x recollindex
  recollindex -z
  spelunk-setup
  ```

## Troubleshooting

- **Nothing happens when you type `in:`.** Restart the launcher (step 5 above) and check that
  `/usr/lib/pop-launcher/plugins/spelunk` exists.
- **No results, or missing recent files.** Check that the indexer is running with
  `pgrep -x recollindex`. If it is not, run `spelunk-setup` and read
  `~/.local/state/spelunk/indexer.log`.
- **The indexer stops by itself.** An autostart entry that was created before spelunk, for example
  from the Recoll window, may lack the `-x` option. Without it, the indexer exits when it cannot see
  an X11 session, which is the normal case on Wayland. `spelunk-setup` keeps your entry and warns
  about it: add `-x` to its `Exec` line, then run `pkill -x recollindex; spelunk-setup`.
- **Results appear twice.** Another copy of the plugin exists, usually under
  `~/.local/share/pop-launcher/plugins/`. Remove it and restart the launcher.
- **Something else went wrong.** The plugin writes its errors to `~/.cache/recoll-launcher.log`.

## Limitations of this version

- Errors appear only in that log, not in the launcher.
- Matches are not highlighted, and a file opens at its start, not at the match.
- Exclusions match file names, not contents (see Security).

The first two are planned: see the [open issues](https://github.com/AtomikBioHazard/spelunk/issues).

## Uninstall

```bash
sudo apt remove spelunk
pkill -x recollindex
rm -f ~/.config/autostart/recollindex.desktop
rm -rf ~/.local/state/spelunk
rm -f ~/.cache/recoll-launcher.log
pkill -x cosmic-launcher; pkill -x pop-launcher
```

Skip the `autostart` line if that entry was yours before you installed spelunk. Removing the package
does not touch your home directory, so your Recoll configuration and index stay in `~/.recoll`: delete
that directory only if you do not use Recoll for anything else.

## Contributing and licence

Bug reports and pull requests are welcome; the rules are in
[CONTRIBUTING.md](https://github.com/AtomikBioHazard/spelunk/blob/main/CONTRIBUTING.md). spelunk is
released under the MIT licence.
