# ACS: Agnostic Config Suites
*(The Local Sovereign Operating System & Control Cockpit for Autonomous AI Agents)*

<div align="center">
<img src="https://dl.uikode.com/logo.svg" width="160" alt="ACS Logo">

![ACS](https://img.shields.io/badge/ACS-Agnostic_Config_Suites-blue?style=for-the-badge)
![Version](https://img.shields.io/badge/Version-1.42.0-orange?style=for-the-badge)
![License](https://img.shields.io/badge/License-Proprietary-red.svg?style=for-the-badge)
![Status](https://img.shields.io/badge/Stack-Production_Ready-brightgreen?style=for-the-badge)

**Stop burning tokens. Stop freezing terminals. Take back sovereign control.**<br>
*(Berhenti membakar token. Berhenti mengalami terminal freeze. Ambil kembali kendali berdaulat.)* 

[English](#english) | [Bahasa Indonesia](README.id.md)
</div>

---

<a id="english"></a>
## 🇺🇸 English

### 📖 About
**The AI Coding Revolution Needs a Sovereign Foundation**

You run AI coding agents to ship world-class software, not to waste hours untangling fragile configurations or watching your context window vanish before writing line 1.

**Agnostic Config Suites (ACS)** is a high-performance **Local Sovereign Operating System**. It turns unpredictable AI coding assistants into an unbreakable, deterministic, cost-optimized engineering powerhouse.

---

### 📦 Installation

To download and install the official `acs` binary, generate your single-use 8-character **Download Code** from the Member Portal at [uikode.com/member](https://uikode.com/member):

**Windows** (PowerShell Administrator):
```powershell
$env:ACS_DOWNLOAD_CODE="<YOUR_CODE>"; irm https://dl.uikode.com/install.ps1 | iex
```

**Linux / macOS** (Bash / Zsh):
```bash
ACS_DOWNLOAD_CODE="<YOUR_CODE>" curl -fsSL https://dl.uikode.com/install.sh | bash
```

---

### ⚡ Quick Start & License Activation

ACS is protected by a proprietary commercial license:

1. **Activate License**:
   ```bash
   # Direct terminal activation
   acs activate <your-license-key>

   # Or log in via authorized GitHub account
   acs login
   ```

2. **Initialize Workspace & Verify System Health**:
   ```bash
   # Setup workspace, tools & rules
   acs setup

   # Run health checks and auto-repair
   acs doctor --fix
   ```

3. **Start the Stack & Local Cockpit**:
   ```bash
   acs start
   ```
   *Dashboard cockpit launches at `http://127.0.0.1:20130`.*

---

### 🛡️ Enterprise Privacy & Local Sovereignty

- **Commercial License Protection**: Valid license required for operation. Seamless validation designed for enterprise privacy and offline stability.
- **Local Data Sovereignty**: All prompt histories, project metrics, and configurations stay 100% on your local machine. Zero external data sharing.
- **Silent Background Operation**: Services and background tools run completely in the background without intrusive terminal popups or desktop interruptions.
- **Resilient Service Architecture**: Dashboard and proxy services run with independent lifecycles to ensure continuous uptime during maintenance.
- **Panic Shield & Boundary Protection**: MCP serve loop protected with panic shield, isolated subprocess execution streams, and modular package boundary claim guards.
- **Watchdog & Daemon Coordination**: Prevents dual-healer race conditions for headroom, adds streak resilience, dial retry health probes, and zombie process recovery.
- **Blueprint Phase Gate & Hook Engine**: Native git hook integration, pretool git commit phase gate interceptors, and smart staged files context evaluation.
- **Fastpath Package Metadata**: Optimized pip component updater with fallback paths and SSOT multi-dist-info SemVer metadata parsing.
- **Synaptic Memory & Second Brain**: FTS5 lexical recall in production (`mode=none` honesty-only default), pure-Go SQLite `vec0` driver, an opt-in local embedding tier proven in tests but disabled by default, explicit bi-temporal `save_fact`/`recall_fact` tools (no auto-extraction), project isolation, superseded retention purge, and granular query cache invalidation.
- **Gateway & Router Consolidation**: Unified model proxy with interactive key reveals, SSOT gateway resolution, and custom model fetch proxy.
- **9Router Combo Management & Model Routing**: Full CRUD handlers and reactive combo store mutations with cache synchronization, reusable ComboManagerModal with reordering integrated into HermesConfigPanel, PresetManagerDialog, and ClaudeModelRouting, along with an active combos section and relaxed provider filters.
- **Progressive Diagnostics & Tier Isolation**: Progressive diagnostic SSE streaming consumer with real-time tier latency badges, tier isolation, decoupled `/v1/models` catalog timeout, and progressive health check routines.
- **Tombstone Awareness & Seeder Persistence**: Transactional combo tombstone recording with dual cache invalidation, antigravity mitm seeder tombstone parity, seed-once persistence, and canonical active model alignment.
- **Dashboard & Usage Intelligence**: 4-in-1 usage & cache efficiency card, rich timeline tooltips with hourly display labels on token usage charts, and dynamic versioned welcome announcement & changelog engine.
- **Setup Enhancements**: WezTerm direct installer fallback and pre-existing installation bypass support.

---

### 💻 Modern CLI Command Reference

All operations are unified under the modern `acs` command:

#### Core Operations
| Command | Description |
|---|---|
| `acs activate <key>` | Activate commercial license key on workstation |
| `acs login` | Authenticate and claim license via GitHub OAuth |
| `acs status` | Display service health, ports, and license validity |
| `acs start` | Start ACS background services and local Cockpit (`:20130`) |
| `acs stop` | Gracefully shut down ACS services |
| `acs restart` | Perform zero-downtime hot restart of ACS services |
| `acs doctor [--fix]` | Run environment diagnosis with self-healing repairs |
| `acs update` | Check and install latest version from Sovereign CDN |
| `acs lang [id\|en]` | Switch CLI language between Indonesian and English |
| `acs uninstall` | Cleanly remove ACS, services, and associated path links |
| `acs env [info\|check]` | Inspect toolchain environment, paths, and isolated devtools audit |

#### Service & Infrastructure
| Command | Description |
|---|---|
| `acs service [start\|stop\|status]` | Manage OS background service |
| `acs dashboard` | Dashboard Web UI manager (`:20130`) |
| `acs scheduler` | Autonomous task scheduler & auto-heal watchdog |
| `acs gateway` | Manage multi-account AI gateways |
| `acs router` | Control multi-provider load-balancing proxy |
| `acs setup` | Re-initialize workspace environments and agent rules |

#### Agentic Ecosystem & Tools
| Command | Description |
|---|---|
| `acs kanban` | Local visual task management |