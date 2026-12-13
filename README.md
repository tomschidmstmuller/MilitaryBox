# KRNL AI Terminal

A Bash-native terminal assistant built on the Py_Chatbox lineage: **KRNL**,
**PookieGPT**, and **ELIZA** in one offline, persistent chat loop.

KRNL is intentionally rule-based. It recognises intents, retrieves stored
memories, tracks rank and XP, and renders a pure-ANSI terminal UI. It is **not**
an LLM and does not pretend to be one. An optional external LLM hook exists but
is disabled by default.

```text
╔══════════════════════════════════════╗
║           KRNL AI TERMINAL           ║
║         Personal AI Assistant        ║
╚══════════════════════════════════════╝

[KRNL] System initialized.
[KRNL] Memory loaded: 0 fact(s).
[KRNL] Profile loaded: cadet | Recruit | 10 XP.
[KRNL] Ready. Type /help for commands.

USER > hello
KRNL > Hey, cadet. PookieGPT personality core is online and pretending to be professional.
       How are you running today?
```

## Requirements

- **Bash 4.3+** (Git Bash on Windows, or Bash on Linux/macOS)
- **One JSON backend**:
  - Python 3 (standard library only), or
  - Perl with the core `JSON::PP` module
- No internet connection, API key, package manager, or admin rights required.

Git Bash ships everything needed. The app detects the backend automatically:
Python 3 first, Perl fallback. On a machine without a working Python, the Perl
helper is used transparently.

## How to Launch

There is no install, build or package-manager step. Open a terminal and run
`main.sh` with Bash.

### Windows — Git Bash (recommended)

1. Install [Git for Windows](https://git-scm.com/download/win) if you do not
   already have it. Git Bash ships the Bash, Perl and core tools KRNL needs.
2. Open **Git Bash** from the Start menu (or right-click the project folder and
   choose *Git Bash Here*).
3. Move into the project directory:

   ```bash
   cd /c/Users/Admin/Desktop/StaleMates
   ```

4. Start the assistant:

   ```bash
   bash main.sh
   ```

### Windows — PowerShell or cmd

If you prefer PowerShell, call Git Bash explicitly:

```powershell
cd C:\Users\Admin\Desktop\StaleMates
& 'C:\Program Files\Git\bin\bash.exe' main.sh
```

From `cmd.exe`:

```bat
cd /d C:\Users\Admin\Desktop\StaleMates
"C:\Program Files\Git\bin\bash.exe" main.sh
```

### Linux and macOS

```bash
cd /path/to/StaleMates
bash main.sh
```

For a direct launch you can also make it executable once:

```bash
chmod +x main.sh
./main.sh
```

### What you will see

On startup KRNL prints its banner, loads your saved profile and memory, then
waits at the `USER >` prompt. Type `/help` to list commands, chat normally for
intent-based replies, and leave with `/exit` or Ctrl+D. Progress is saved
automatically between launches.

### Launch options

```bash
bash main.sh --help                                  # show all options
bash main.sh --no-banner --no-color                  # plain, quiet startup
bash main.sh --no-clear                              # keep the terminal scrollback
bash main.sh --storage /path/to/alternate/storage    # use a separate data dir
```

The app can be launched from any working directory; it resolves its own files
relative to `main.sh`, so it does not matter where your shell currently is.

## Commands

Commands always begin with `/` and are handled separately from conversation.

| Command | Action |
|---|---|
| `/help` | Show the command reference |
| `/status` | Profile, rank, XP, stress, memory and history panel |
| `/memory` | List every stored fact with ids |
| `/remember <text>` | Store a fact permanently |
| `/forget <id\|last>` | Remove one fact |
| `/history [n]` | Show the last `n` exchanges (default 10) |
| `/reset` | Wipe XP, rank progress, memory and history (asks first) |
| `/eliza [exit]` | Enter or leave reflective ELIZA mode |
| `/name <callsign>` | Change the displayed profile name |
| `/config` | Show effective runtime configuration |
| `/save` | Verify and force storage writes |
| `/about` | Version and project lineage |
| `/clear` | Clear the screen |
| `/exit` | Save and leave |

`/reset` keeps the callsign, study/goal fields and configuration; XP, rank
progress, memory and history are cleared.
Ctrl+C interrupts the current input, Ctrl+D exits cleanly.

## Conversation

Natural input goes through an intent engine instead of commands. Supported
topics include:

- Greetings and mood checks (with follow-up mood detection)
- Stress, burnout, school, deadlines and study pressure
- Programming, debugging, Git and compiler errors
- Identity, capabilities and project lineage
- Stored-memory recall (`what do you remember`, `what is my favourite colour`)
- Jokes, thanks, farewells, date/time
- Safe integer arithmetic (`what is 6*7`, `10 / 3`) with no `eval`
- ELIZA-style reflective fallback when no intent matches

Replies are chosen from randomized variations and are formatted with the
current callsign, rank and XP. Follow-ups such as `why`, `how so` or
`tell me more` build on the current topic for the session.

### Ranks and XP

Conversation awards 1–4 XP, with extra XP for identity, memory and emotional
topics. Ranks are data-driven from `storage/ranks.json`:

| Rank | XP |
|---|---:|
| Recruit | 0 |
| Private | 100 |
| Corporal | 300 |
| Sergeant | 600 |
| Lieutenant | 1000 |
| Captain | 1500 |
| Major | 2100 |
| Colonel | 2800 |
| General | 3600 |

Promotions are announced inline and saved immediately.

## Project Map

```text
KRNL/
│
├── main.sh                      # Main Bash entry point
├── README.md                    # Project documentation
├── LICENSE                      # MIT License
│
├── config/
│   └── settings.conf            # Runtime and UI configuration
│
├── engine/
│   ├── response.sh              # Intent recognition and response generation
│   ├── commands.sh              # Slash-command dispatcher
│   ├── memory.sh                # Memory, profile and history management
│   └── context.sh               # Session conversation context
│
├── modules/
│   ├── pookiegpt.sh              # PookieGPT personality and dialogue
│   ├── krnl.sh                   # KRNL personality, ranks and XP
│   └── eliza.sh                  # ELIZA reflective conversation engine
│
├── lib/
│   ├── ui.sh                     # ANSI terminal interface
│   ├── utils.sh                  # Shared utilities and configuration loader
│   ├── storage.py                # Python JSON storage backend
│   └── storage.pl                # Perl JSON storage fallback
│
├── storage/
│   ├── profile.json              # User profile and progression
│   ├── memory.json               # Persistent memories
│   ├── history.json              # Conversation history
│   ├── ranks.json                # Rank progression definitions
│   └── config.json               # Storage configuration
│
├── tests/
│   └── run_tests.sh              # Functional test suite
│
├── docs/
│   └── LEGACY_PYTHON.md          # Original Python developer handoff
│
├── source/
│   ├── merged.py                 # Original merged Python application
│   ├── responses.json            # Original PookieGPT responses
│   ├── doctor.txt                # Original ELIZA script
│   ├── ranksystem_static.json    # Original rank definitions
│   ├── user.json                 # Legacy user data
│   ├── memory.json               # Legacy memory data
│   └── users.json                # Legacy user records
│
├── data/                         # Original dictionary data
├── processed/                    # Processed dictionary output
│
└── merge.py                      # Original dictionary merger
```

## Configuration

`config/settings.conf` is a shallow `KEY=value` file. It is parsed by Bash as
data and is **never sourced or evaluated**.

| Key | Default | Purpose |
|---|---|---|
| `ASSISTANT_NAME` | `KRNL` | Label shown for replies |
| `USER_LABEL` | `USER` | Label shown at the prompt |
| `CLEAR_ON_START` | `1` | Clear the screen on interactive startup |
| `COLOR_MODE` | `auto` | `auto`, `always`, `never` |
| `TYPEWRITER` | `0` | Type replies character by character |
| `TYPEWRITER_DELAY` | `0.004` | Delay between characters |
| `HISTORY_DISPLAY_LIMIT` | `10` | Default `/history` count |
| `MAX_INPUT_LENGTH` | `2000` | Reject over-long input |
| `ALLOW_ELIZA_MODE` | `1` | Permit `/eliza` |
| `LLM_ENABLED` | `0` | Enable the optional external LLM hook |
| `LLM_ENDPOINT` | empty | OpenAI-compatible chat-completions URL |
| `LLM_MODEL` | empty | Model name sent to the endpoint |
| `LLM_API_KEY_ENV` | `KRNL_LLM_API_KEY` | Env var holding the bearer token |
| `LLM_TIMEOUT` | `20` | `curl` timeout in seconds |

`storage/config.json` holds storage-specific limits (`history_limit`,
`memory_limit`) and the LLM fields used by the helper. Edit it through
`lib/storage.pl config-set <key> <value>` (or the Python helper) to avoid
formatting mistakes.

### Optional LLM hook

Disabled by default and never called unless all of these are set:

1. `LLM_ENABLED=1` in `config/settings.conf`
2. A non-empty `LLM_ENDPOINT`
3. `curl` on `PATH`
4. The API key in the environment variable named by `LLM_API_KEY_ENV`

The request is JSON-escaped by the storage helper, and the response is parsed
locally. If anything fails, the offline rule engine answers instead. Memory,
history and XP never leave the machine.

## Storage

The Bash front-end never parses JSON with `sed` or `awk`. It calls the storage
helper, which:

- Creates missing files with safe defaults.
- Writes atomically through a temporary file and rename.
- Backs up unreadable files as `*.corrupt-<timestamp>-<pid>` and restores
  defaults instead of crashing.
- Normalises hand-edited data and keeps ids consistent.
- Limits history and memory by configuration.

Choose a backend explicitly when needed:

```bash
KRNL_STORAGE_BACKEND=perl  bash main.sh
KRNL_STORAGE_BACKEND=python bash main.sh
```

### Files

| File | Contents |
|---|---|
| `storage/profile.json` | Callsign, title, rank, XP, messages, stress, study, goal, timestamps |
| `storage/memory.json` | `facts[]` with `id`, `text`, `created`, `source`; `next_id` |
| `storage/history.json` | `entries[]` with `time`, `user`, `ai`, `intent` |
| `storage/ranks.json` | Ordered `name`/`score` rank table |
| `storage/config.json` | Limits and LLM fields used by the JSON helper |

### Legacy migration

On first initialisation (when `storage/profile.json` does not exist), the
helper imports the old `source/user.json` and, where available,
`source/memory.json`. Existing legacy files are read-only; they are never
modified or deleted. Set `KRNL_IMPORT_LEGACY=0` to skip importing.

The seeded profile in this repository comes from the legacy cadet record
(`cadet`, 10 XP, study `it`). The old rank label `Fresh Cadet` is mapped onto
the current rank table.

## Testing

```bash
bash tests/run_tests.sh
```

The suite uses isolated temporary storage and covers:

- Storage initialisation, atomic writes, profile/XP/rank promotion
- Memory add, duplicate detection, search, forget, Unicode round-trips
- History add/list/count and config validation
- Corrupt JSON backup and missing-file recovery
- Reset behaviour
- End-to-end piped conversations, persistence across runs
- ELIZA mode, command handling, empty and over-long input
- Corrupt storage during app startup and launching from another directory

The app also works non-interactively, which makes it easy to script smoke tests:

```bash
printf 'hello\n/status\n/exit\n' | bash main.sh
```

## Troubleshooting

**`bash` is not recognised in PowerShell**
Use Git Bash, or invoke it explicitly:
`& 'C:\Program Files\Git\bin\bash.exe' main.sh`.

**`No JSON backend found`**
Install Python 3, or ensure Perl with `JSON::PP` is on `PATH`
(`perl -MJSON::PP -e 1`). Then run `bash main.sh --no-banner` again.

**Garbled colours or box characters**
Use a UTF-8 terminal. Disable colour with `--no-color` or set
`COLOR_MODE="never"`. `/clear` is skipped automatically when output is piped.

**Corrupt JSON warnings**
The message names the backup file. The app has already written a clean default.
Restore the backup only after inspecting it.

**Progress is not saved**
Check `/status`; the panel shows the active backend and storage directory. If
it says unavailable, the session is memory-only. Run `/config` and `/save` for
details.

**Ctrl+C at the prompt**
It cancels the current input and returns to the prompt. Ctrl+D or `/exit` ends
the session.

## Legacy Python Application

The original Py_Chatbox implementation is preserved under `source/` and is not
required to run the Bash app:

- `source/merged.py` — combined PookieGPT, KRNL and ELIZA implementation
- `source/responses.json` — original PookieGPT dialogue material
- `source/doctor.txt` — original ELIZA script
- `source/ranksystem_static.json` — original rank thresholds
- `source/user.json`, `source/memory.json`, `source/users.json` — legacy runtime data

The complete original developer handoff is kept at
[`docs/LEGACY_PYTHON.md`](docs/LEGACY_PYTHON.md), including module details,
ELIZA internals, authentication notes and known technical debt.

[![Architecture diagram](https://gitdiagram.com/diagram-badge.svg)](https://gitdiagram.com/armyofluck/stalemates?utm_source=readme&utm_medium=badge)

The unrelated StaleMates dictionary/data-processing files (`merge.py`,
`filter.py`, `Li0n-merge.py`, `data/`, `processed/`) are left untouched.

## License

MIT. See [`LICENSE`](LICENSE).
