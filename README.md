# UALink UPLI VIP

A UVM verification IP for the **UALink Protocol Level Interface (UPLI)**, the interface between an
accelerator (or switch) and the UALink Transaction Layer (TL). It follows the
UALink 200 Rev 1.0 specification (Chapter 2 UPLI, Chapter 4 reset/connection, Chapter 5 TL).

It provides:

- a **UPLI Originator agent** — drives the Request and OrigData channels, receives responses
- a **UPLI Completer agent** — receives Requests/OrigData, returns credits, drives responses
- a **TL environment** — the TL's two UPLI ports, TX and RX flit transactors and TL flow control <!-- [tl-flit] -->
- a **peer-to-peer testbench**: Accelerator A and Accelerator B, each with application-side
  and TL-side UPLI agents, joined TL-to-TL

---

## 1. Quick start

```bash
git clone git@github.com:git-scaledge/UALINK.git
cd UALINK

# load VCS (site specific), then check
echo $VCS_HOME

make -C tests/tb_ualink_upli_back_to_back_sys/sim clean comp
make -C tests/tb_ualink_upli_back_to_back_sys/sim run UVM_TEST=upli_hndshk_test VERBOSITY=UVM_MEDIUM
```

A passing run ends with `UVM_ERROR : 0` in the report summary.

Tested with **VCS Q-2020.03** and **UVM 1.1c** (`-ntb_opts uvm` when `UVM_HOME` is not set).

> The server login shell is csh/tcsh. Bash-only syntax such as `<<'EOF'` heredocs does not work
> there; run bash scripts with `bash script.sh`.

---

## 2. Directory layout

```
UALINK/
├── README.md
├── doc/                                   UALink_VIP_Architecture.pdf
├── ualink_include/
│   ├── define/ualink_upli_defines.sv      signal widths, number of agents/interfaces
│   ├── includes/*.incl                    file lists pulled into the packages
│   ├── interface/                         originator, completer and top UPLI interfaces
│   └── package/                           ualink_upli_pkg, ualink_upli_enum_pkg, ualink_tl_pkg
├── src/                                   transactions and configuration classes
│   ├── ualink_upli_transaction.svh        base item: all 4 channels + credit fields
│   ├── ualink_upli_orignator_transaction.sv / ualink_upli_completer_transaction.sv
│   ├── ualink_upli_config.sv              per-agent config (widths, credits, bifurcation)
│   ├── ualink_upli_env_config.sv          env config: number of agents, vif, per-agent configs
│   ├── ualink_upli_common.sv              credit counters / handshake flags shared by agents
│   ├── ualink_system_config.sv            the whole setup: devices, stations, ports <!-- [sys-cfg] -->
│   ├── ualink_device/station/port_config.sv, ualink_system_types.sv   its parts
│   └── ualink_tl_transaction.sv           TL flit / half-flit item
├── ualink_upli_orignator_agent/           agent, driver, monitor, sequencer, *_common classes
├── ualink_upli_completer_agent/           agent, driver, monitor, sequencer, *_common classes
├── ualink_upli_env/ualink_upli_env.sv     creates N originator + N completer agents
├── ualink_upli_env/ualink_upli_coverage.sv  functional coverage of one UPLI link <!-- [cov] -->
├── Transaction_Layer/
│   ├── ualink_tl_env/                     TL env: tl_rx_agent, tl_tx_agent, tl_core, adapters
│   ├── ualink_tl_common/                  packet, codecs, config, flow control, core, link
│   ├── ualink_tl_tx_flit_transactor/      TL packets -> 64-byte TL flits
│   ├── ualink_tl_rx_flit_transactor/      64-byte TL flits -> TL packets
│   └── ualink_tl_adapter/                 UPLI transactions <-> TL packets
├── Data_Link_Layer/                       DL endpoint ualink_dl_env, see its README.md <!-- [dl] -->
├── Data_Link_Layer/tb/                    test bench of the DL alone; its env/ has the PL link model
└── tests/tb_ualink_upli_back_to_back_sys/
    ├── top/ualink_upli_top.sv             clock, reset, interface, run_test()
    ├── hdl/ualink_upli_hdl_wrapper.sv     wires originator[i] <-> completer[i]
    ├── pkg/ualink_upli_env_pkg.sv         test package: includes env, sequences, tests
    ├── env/                               ualink_upli_basic_env and its parts (device, station, link)
    ├── test/                              tests and sequences
    └── sim/Makefile                       compile / run / waves
```

The Makefile compiles only `top/ualink_upli_top.sv`; every other file is found through the
`+incdir+` paths and `` `include `` lines. **A new file in an existing folder needs no Makefile change.**

---

## 3. Testbench architecture

The testbench models **two accelerators, A and B**, each with its own UPLI interface,
application-side UPLI agents and TL-side UPLI agents. TL-A and TL-B exchange **64-byte TL FLITs**
over two links (see [TL FLIT path](#tl-flit-path-)), through a DL endpoint below each TL
(see [DL path](#dl-path-)). <!-- [tl-flit] --> <!-- [dl] -->

```
 ualink_upli_top
 ├── upli_if   + u_upli_hdl_wrapper     Accelerator A, station 0  (config_db "upli_vif")
 ├── upli_if_b + u_upli_hdl_wrapper_b   Accelerator B, station 0  (config_db "upli_vif_b")
 └── gen_stn[1]                         station 1 of A and B      ("upli_vif_s1", "upli_vif_b_s1")
     each: upli_orignator_interface[0..1] <-> upli_completer_interface[0..1]

 uvm_test_top
 └── m_env (ualink_upli_basic_env)      built from ualink_system_config, see section 7
     ├── acc_0 (ualink_device_env)      Accelerator A, ID 0x00A
     │   ├── stn_0 (ualink_station_env)
     │   │   ├── upli_env   application: upli_orignator_agent_0 (A0), upli_completer_agent_0 (A1)
     │   │   ├── tl_env     TL-A:        tl_rx_agent (completer, A0), tl_tx_agent (originator, A1),
     │   │   │                           and for each port a TL core with its adapters
     │   │   ├── dl_0..dl_3              DL endpoint of each port
     │   │   ├── tdm_app, tdm_tl         check the turns of the ports on links A0 and A1
     │   │   └── req_fifo, rsp_fifo      received by TL-A, to be driven on UPLI
     │   └── stn_1 (ualink_station_env)  the same parts
     ├── acc_1 (ualink_device_env)      Accelerator B, ID 0x00B, the same parts with links B0 and B1
     ├── one ualink_port_link per port and direction, 16 in all, each with
     │   ├── tl_link_*                  FLITs from the sending TL, compared after the DL
     │   ├── pl_*                       link between the DLs, in place of the PL
     │   └── dl_log_*                   DL Flit log, for example dl_from_acc00A_s0p0.log
     └── one scoreboard per direction and station
```

This is the default setup: **2 stations with 4 ports (x1) each, so 8 ports per accelerator**. Port *p* of
station *s* of A is linked to port *p* of station *s* of B. The ports of a station share its UPLI bus and
take turns, one clock each (TDM, spec 2.5); each port has its own credits, TL, DL and link. All
stations of an accelerator use its one memory. Section 7 says how to change the setup. <!-- [ports] -->

`m_env` has short names for station 0, port 0: `upli_env`, `tl_env`, `dl_a` and `upli_env_b`,
`tl_env_b`, `dl_b` for A and B, `tl_link_a2b`, `pl_a2b`, `dl_log_a2b` with their `_b2a` partners, and the
scoreboards `sb_a2b` and `sb_b2a`. The tests and the text below use them. For the other ports use
`m_env.acc[a].stn[s]`, `m_env.link_of(a, s, p)` (the link that A or B sends on) and `m_env.sb[a][s]`.
The tests for one port run on station 0, port 0. All are set in `connect_phase`. <!-- [sys-cfg] -->

| Link | Originator side | Completer side | Carries |
|---|---|---|---|
| A0 | `upli_env.upli_orignator_agent_0` (A app) | `tl_env.tl_rx_agent` (TL-A) | A's requests into TL-A; responses back to A |
| A1 | `tl_env.tl_tx_agent` (TL-A) | `upli_env.upli_completer_agent_0` (A app) | B's requests out of TL-A to A |
| B0 | `upli_env_b.upli_orignator_agent_0` (B app) | `tl_env_b.tl_rx_agent` (TL-B) | B's requests into TL-B |
| B1 | `tl_env_b.tl_tx_agent` (TL-B) | `upli_env_b.upli_completer_agent_0` (B app) | A's requests out of TL-B to B; B's responses back |

**A → B read/write and its response:**

```
A app originator --A0--> TL-A completer ==FLITs, tl_link_a2b==> TL-B originator --B1--> B app completer
A app originator <--A0-- TL-A completer <==FLITs, tl_link_b2a== TL-B originator <--B1-- (auto_response)
```

- A TL completer collects each Request with all its OrigData beats and writes it to
  `comp_driver.req_out_ap`.
- A TL originator collects each WrRsp and each complete RdRsp burst and writes it to
  `orig_driver.rsp_out_ap`.
- `ualink_p2p_fwd_req_seq` / `ualink_p2p_fwd_rsp_seq` (in `env/ualink_p2p_fwd_seqs.sv`) run in
  the `run_phase` of each station and drive what a TL received from its peer on that TL's sequencers.
- A completer with `auto_response = 1` answers every request: Read/AtomicR → RdRsp with data,
  everything else → WrRsp; status OKAY, tag echoed.

Interfaces are assigned in `ualink_upli_env.sv` and `ualink_tl_env.sv` with
`upli_vif.get_orignator_if(n)` / `get_completer_if(n)`.

### TL FLIT path <!-- [tl-flit] -->

```
UPLI item -> tx_adapter -> packet -> credits -> codecs -> TX packer -> FLITs -> link
link -> RX transactor -> codecs -> packet -> rx_adapter -> UPLI item -> driver
```

| Class | Job |
|---|---|
| `ualink_tl_packet` | one request or response with data, byte enables and poison; used by all blocks below |
| `ualink_tl_control_codec`, `ualink_tl_data_codec` | fields and data half-flits, spec 5.1.1, 5.3, 5.9 |
| `ualink_tl_tx_flit_transactor` | request and response queues, credits, packing |
| `ualink_tl_rx_flit_transactor` | works out what each half-flit is, rebuilds packets, reports illegal FLITs (`TL_RX`) |
| `ualink_tl_credit_mgr` | TL flow control (`TL_FC`) |
| `ualink_tl_core` | TX + RX + flow control of one TL |
| `ualink_tl_link` | gives the FLITs to the DL, compares what comes back, delivers one FLIT per clock, in order; writes `tl_from_acc<ID>_s<station>p<port>.log` |
| `ualink_tl_tx_adapter`, `ualink_tl_rx_adapter` | UPLI items to packets and back (`TL_ADAPTER`) |

**Supported:** uncompressed Read, Write, WriteFull, UPLI Write Message, AtomicR, AtomicNR and their
responses, 1 to 4 beats, poisoned beats. TX puts one request or response in a control half-flit; RX
also accepts several.

FLITs per transaction with 64 bytes: Write 2, Write Response 1, Read 1, Read Response 2.

**Byte enables.** They travel in one 256-bit half-flit after the data. Bit *n* belongs to byte *n* of
the aligned 256-byte block, not to byte *n* of the transfer: a 64-byte Write at offset 128 uses bits
128..191. The spec states this for Atomics only; the VIP does the same for Writes and Write Messages.
A peer that places Write byte enables from bit 0 differs unless the address is 256-byte aligned.

**Flow control** (spec 5.8). Four credit classes: requests, responses, request data, response data
(data: one per 64-byte beat), each as Pool or per VC. After reset each TL releases its credits, then sends the
Initial Credit Release Complete message; nothing else is sent before that. VC credits are used
first, then Pool. A credit goes back when the packet is out on UPLI, not when it arrives, so a slow
application stops the peer. At the end of every test the credits must add up.

Settings are in `m_env.tl_env.tl_cfg` and `m_env.tl_env_b.tl_cfg` (`ualink_tl_config`); change them in
`end_of_elaboration_phase`:

| Field | Default | Meaning |
|---|---|---|
| `init_credits[class][kind]`, `set_credits(kind, cmd, data)` | Pool: 8 CMD, 16 data | buffers this TL gives its peer; kind 0..3 = VC, 4 = Pool |
| `fc_enable` | 1 | 0 or `+TL_FC_OFF=1`: send without credits |
| `credit_return_delay` | 0 | clocks before a credit is returned |
| `hold_return[class]`, `drop_returns` | 0 | keep or lose credits, for tests |
| `upli_credit_kind` | `TL_UPLI_POOL` | UPLI credit the TL asks for when it drives UPLI: Pool, VC or alternating. FLITs do not carry it |

`+TL_PASSTHROUGH=1` goes back to handing whole UPLI items from TL to TL, without FLITs and so without
the DL, to find out whether a failure comes from the TL or the DL.

### DL path <!-- [dl] -->

```
TL-A -> tl_link_a2b -> dl_a -> pl_a2b -> dl_b -> tl_link_a2b -> TL-B
TL-B -> tl_link_b2a -> dl_b -> pl_b2a -> dl_a -> tl_link_b2a -> TL-A
```

`ualink_upli_basic_env` creates and connects the DL itself, so every test goes through it. Both ends
run with link level replay (`dl_cfg.llr_enable = 1` in each port config, DL Release 2). A UPLI reset also restarts the DL.

- `tl_link_*` compares every FLIT that leaves the DL with the FLIT the TL sent (`TL_DL` error).
- `m_env` keeps the run phase open until the last FLITs have arrived (20 us at most), then checks that
  none is missing.
- Each run reports `FLITs through the DL: ...` and `DL replay: ... corrupted, ... replays`.

| Plusarg | Meaning |
|---|---|
| `+DL_CORRUPT_FLIT=<n>` | a CRC error in payload DL Flit n of A → B; the replay must repair it |
| `+DL_CORRUPT_RATE=<n>` | CRC errors in n of 1000 DL Flits, both directions |
| `+DL_DELAY=<n>` | n more flit times on the link, default 2 |

Limits: the TL cannot be stalled during a replay (spec 6.6.1), so FLITs wait in a queue of the DL. The
PL is a link model (`ualink_dl_tb_cw_link`). `upli_parity_test` allows 600 ns for each check and a
recovery can take longer, so do not run it with `+DL_CORRUPT_RATE`.

A UPLI driver needs a new item at a clocking event. An item that reaches an idle driver at
another time loses its first beat, so after a `#delay` a test must wait for `upli_orignator_mon_cb`.

### Agent structure

Each agent is a thin UVM shell; the protocol logic is in plain classes handed to the driver and monitor:

| Class | Role |
|---|---|
| `*_common` | samples credits and handshake signals, keeps credit counters |
| `*_active_common` | driver logic: connection handshake, channel driving, credit release |
| `*_monitor_common` | monitor sampling of the channels it observes |
| `*_driver` / `*_monitor` | call `common.start()` after each reset, stop it on reset |

### Protocol flow implemented

1. **Reset** — `upli_resetn` low for 100 ns, de-asserted on a clock edge.
2. **Connection handshake** (spec 4.3) — `OrigClkReq`→`CompClkAck` and `CompClkReq`→`OrigClkAck`;
   no beat or credit moves until all four are high.
3. **Initial credits** (spec 2.6) — the completer releases Request and OrigData credits on every port,
   first Pool credits, then VC credits <!-- [spec-fix] --> (up to 4 per cycle, `*Num` = value+1), and then asserts `*CreditInitDone` of that port.
   A sender waits, per port and per channel, until `*CreditInitDone` was high for
   `cfg.credit_init_done_cycles` clocks in a row (default 2; the spec asks for more than 1), then
   ignores the signal until reset. A Read waits for the Request channel; a Write/Atomic for Request
   and OrigData; a WrRsp / RdRsp for its own channel. <!-- [credit-init] -->
4. **Request** — the originator sends only when it holds a credit: a Read needs 1 Request credit,
   a Write/Write Message/Atomic needs 1 Request credit + `ReqNumBeats+1` OrigData credits.
   `ReqAuthTag` (and the AuthTags of the responses) is driven as 0, also between beats, unless
   `cfg.auth_active = 1`. <!-- [spec-fix] -->
5. **OrigData** — beat 0 in the same cycle as `ReqVld`, the other beats in the next turns of its port,
   `OrigDataOffset` 0,1,2,3 and `OrigDataLast` on the final beat. Every command with `ReqCmd[5] = 1`
   has data, Write Messages too; one given no `orig_data` is sent with all-zero beats. <!-- [spec-fix] -->
6. **Response credits** — each originator releases WrRsp and RdRsp credits (Pool, then VC) on every port and asserts
   `WrRspCreditInitDone` / `RdRspCreditInitDone` of that port.
7. **Responses** — a completer drives WrRsp (1 beat, 1 credit) and RdRsp (all beats in turns of its port, without a gap,
   `RdRspOffset`, `RdRspLast`, one credit per beat).
   <!-- [spec-fix] --> A Read gets one RdRsp beat per 64-byte block it touches (spec 2.8): 8 bytes at
   address 60 are 2 beats. AtomicR gets 1. A Write Message is answered as its type in `ReqMetaData`
   says (spec table 2-7): 0x02 with a RdRsp of one beat, all others with a WrRsp; it does not touch
   the memory. Vendor defined types (0xF0-0xFF) get a WrRsp; override `expects_rd_rsp()` if yours
   differ.
   Each beat uses a Pool credit or a VC credit of its own VC, and `WrRspPool` / `RdRspPool` says which.
   The Pool bit of the response (with `auto_response`: that of the Request) is the kind used first;
   the other kind is used when it runs out.
8. **Memory model** <!-- [mem-model] --> — each accelerator has one byte-addressed memory. It is
   `m_sys_cfg.mem[<accelerator ID>]`, for example `m_sys_cfg.mem['h00B]`, and `cfg.mem` of its completers (`ualink_upli_mem_model`, `bit [7:0] mem[bit [63:0]]`). With `auto_response = 1`
   a Write/WriteFull stores every OrigData byte whose byte enable is 1 at
   `(ReqAddr & ~63) + 64*beat + byte`, and a Read/AtomicR returns RdRsp data from the same
   addresses. A byte that was never written returns `mem.fill_byte` (0xA5), or a random byte
   with `mem.fill_random = 1`, and the RdRsp entry in the transaction log gets a `-- MEM:` line.
   Tests and scoreboards can peek or poke it: `m_cfg_b.comp_cfg[0].mem.read_byte(addr, written)`,
   `write_byte(addr, data)`, `num_bytes()`, `clear()`.
9. **Scoreboard** <!-- [upli-sb] --> — `ualink_upli_env/ualink_upli_scoreboard.sv`, one per direction and
   station in `ualink_upli_basic_env`; for station 0: `sb_a2b` (A's requests: A0 → B1, B's memory) and `sb_b2a`
   (B's requests: B0 → A1, A's memory). Each gets the requester link from the app originator
   monitor and the target link from the peer app completer monitor. It is always on and checks:
   - **Accelerator IDs and ports**: each Request carries the IDs of the config, and all Requests to one
     256-byte region use the same port (spec 2.7.9). Tags are kept per port. <!-- [ports] -->
   - **Tags and responses**, on each link: every Request gets exactly one response with its tag
     (a response with no outstanding request of that tag is an error, so a second response is
     caught); Read/AtomicR get a RdRsp, everything else a WrRsp (a Write Message as its type says);
     no Read or Write crosses a 256-byte boundary <!-- [spec-fix] -->; RdRsp beat count (64-byte blocks touched), `RdRspOffset`, `RdRspLast`, `RdRspNumBeats`; OrigData beat count, offset and last;
     status OKAY; no data error; response Src/Dst IDs are the request's Dst/Src.
   - **Forwarding**: each Request on the target link equals the one sent on the requester link
     (command, accelerator IDs, address, length, beats, `ReqMetaData`, byte enables, enabled data bytes).
     The bytes of a poisoned beat are not compared: the TL replaces them (spec 5.3). <!-- [tl-flit] -->
   - **Data integrity**: a reference memory takes each Write's enabled bytes (requester's data)
     when the Write reaches the target, in the target's order. When a Read reaches the target its
     expected data is taken from the reference memory (never-written bytes = the memory's fill
     byte; not checked with `fill_random`). The RdRsp is compared byte by byte twice: on the
     target link (data out of the completer) and on the requester link (after the TL path), so a
     mismatch says where the data went wrong.
   - **End of test**: nothing outstanding (an error only when the target has
     `auto_response = 1`; otherwise listed as info), and every reference byte equals the target's
     `cfg.mem`.
   Errors use ID `UPLI_SB` (`grep UPLI_SB` the sim log); `report_phase` prints a summary per
   direction. Knobs: `m_env.sb_a2b.dup_tag_is_error` (a request reusing an outstanding tag is a
   warning by default, because the existing sequences pick random tags), `max_byte_errs`.
   The completer monitor (`ualink_upli_completer_monitor_common`) publishes on `comp_mon_ap`
   every Request, OrigData beat, WrRsp, RdRsp beat (`rd_rsp_data[0]` = that beat) and credit
   update it sees, so a completer's link can be checked from the completer side.

---

## 4. Running simulations

Run from the repo root with `make -C tests/tb_ualink_upli_back_to_back_sys/sim <target>`,
or `cd` into that `sim` folder and use plain `make <target>`.

| Target | What it does |
|---|---|
| `make` | `check clean comp run` |
| `make clean` | removes `simv*`, `csrc`, logs, waveform files |
| `make comp` | compiles with VCS (`vcs_compile.log`) |
| `make run` | runs `UVM_TEST` once per seed (`<test>_<seed>.log`) |
| `make fsdb` | recompiles with `DUMP_FSDB` and runs → `upli.fsdb` (Verdi) |
| `make vpd` | recompiles with `DUMP_VPD` and runs → `upli.vpd` (DVE) |
| `make vcd` | recompiles with `DUMP_VCD` and runs → `upli.vcd` |
| `make regress` | compiles, runs every test once with `SEED`, prints `PASSED` / `FAILED` for each <!-- [dl] --> |
| `make regress_dl_err` | the same with CRC errors on the link: 5% of all DL Flits, then one DL Flit |
| `make regress_inj` | one error per run from the injectors of UPLI and DL <!-- [callback] --> |
| `make cov` | functional coverage report → `cov_report/` <!-- [cov] --> |
| `make help` | lists targets and variables |

| Variable | Default | Meaning |
|---|---|---|
| `UVM_TEST` | `ualink_upli_base_test` | test class to run |
| `VERBOSITY` | `UVM_LOW` | `UVM_LOW` / `UVM_MEDIUM` / `UVM_HIGH` |
| `TIMEOUT` | `1000000` | `+UVM_TIMEOUT`, in ns |
| `ITERATIONS` | `1` | number of runs, each with a random seed |
| `SEED` | `1` | seed of the `regress` targets |
| `SIM_ARGS` | unset | extra plusargs for `simv`, e.g. `SIM_ARGS=+NUM_PAIRS=4` |

Examples:

```bash
make -C tests/tb_ualink_upli_back_to_back_sys/sim clean comp
make -C tests/tb_ualink_upli_back_to_back_sys/sim run UVM_TEST=upli_wr_test VERBOSITY=UVM_MEDIUM
make -C tests/tb_ualink_upli_back_to_back_sys/sim run UVM_TEST=upli_wr_test ITERATIONS=5
```

Recompile (`clean comp`) after changing any `.sv` file. Waveform defines are compile-time, so
`fsdb` / `vpd` / `vcd` always recompile.

### Transaction log <!-- [upli-trace] -->

Every run writes a text log of all UPLI traffic, so you can follow transactions without waveforms.
It is always on: no plusarg or make variable is needed.

#### Where it is written

One file per UPLI link, in the folder `simv` runs in (`tests/tb_ualink_upli_back_to_back_sys/sim/`),
overwritten by each run (`make clean` deletes them). Each accelerator has two UPLI links per station, and the
file name says which one it is: `acc<ID>_s<station>_orig<APP|TL>.log`.

| File | Link | Originator | Completer | What you see |
|---|---|---|---|---|
| `acc00A_s0_origAPP.log` | A0 | A's application | TL-A | requests that A makes, and the responses A gets |
| `acc00B_s0_origTL.log` | B1 | TL-B | B's application | the same requests when they reach B, and B's answers |
| `acc00B_s0_origAPP.log` | B0 | B's application | TL-B | requests that B makes, and the responses B gets |
| `acc00A_s0_origTL.log` | A1 | TL-A | A's application | the same requests when they reach A, and A's answers |

Station 1 has the same four files with `s1`. A request is in two files, with the same tag: A's Read is in
`acc00A..origAPP`, then in `acc00B..origTL`; its RdRsp is in the second one first. Each file
starts with a HOW TO READ block, then the column header.

#### Layout

One entry per transaction, printed once its last data beat has arrived, so an entry with several
beats can come after a line with a later Time. Entries with data take several lines (4 dwords per
line) and are followed by a blank line.
Example (values made up):

```
Link        Time(ns) Dir Type        Tag  Cmd/Status        Address         Bytes Beats P VC   CrdLeft           Lat(ns)  Data (hex)
------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------
A0           150.000 RX  CreditInit       Req +2                                        0 pool Req:2
A0           150.000 RX  CreditInit       Dat +2                                        0 pool Dat:2
A0           200.000 TX  Request     01a  READ              000000000001000    64     - 0 pool Req:1
A0           210.000 TX  Request     01b  WRITE             000000000002000   128     2 0 pool Req:0 Dat:0                (D0) 03020100 07060504 0b0a0908 0f0e0d0c  be=ffff
                                                                                                                               13121110 17161514 1b1a1918 1f1e1d1c  be=ffff
                                                                                                                               23222120 27262524 2b2a2928 2f2e2d2c  be=ffff
                                                                                                                               33323130 37363534 3b3a3938 3f3e3d3c  be=ffff
                                                                                                                          (D1) 43424140 47464544 4b4a4948 4f4e4d4c  be=ffff
                                                                                                                               ...  (3 more rows)

A0           230.000 RX  CreditRet        Req +1                                        0 pool Req:1
A0           320.000 RX  RdRsp       01a  OKAY (READ)       000000000001000    64     1 0 pool RdRsp:0           120.000  (D0) 00000000 00000000 00000000 00000000
                                                                                                                               ...  (3 more rows)

A0           330.000 TX  CreditRet        RdRsp +1                                      0 pool RdRsp:1
A0           400.000 RX  WrRsp       01b  OKAY (WRITE)      000000000002000   128     - 0 pool WrRsp:0           190.000
```

#### Columns

| Column | Meaning |
|---|---|
| `Link` | link the transaction was seen on: `A0`, `A1`, `B0`, `B1` (table above) |
| `Time(ns)` | time of the transaction in ns: the cycle of the Request (UPLI is parallel, so all request fields are sent in one cycle) or of the first beat of a response. Write data starts in the Request's cycle and follows in the next turns of its port: one beat every 4 cycles with 4 ports |
| `Dir` | seen from the originator of the link: `TX` = it sends (Request with write data, WrRsp and RdRsp credits), `RX` = it receives (WrRsp, RdRsp, Request and write data credits) |
| `Type` | `Request` = Request plus all its OrigData (write data) beats; `WrRsp` = write response; `RdRsp` = read response with all its data beats; `CreditInit` = initial credits (sent before `*CreditInitDone`); `CreditRet` = credits given back after the receiver took a beat |
| `Tag` | request tag, hex. A response carries the tag of its request |
| `Cmd/Status` | Request: command (`READ`, `WRITE`, `WRITE_FULL`, `WRITE_MESSAGE`, `ATOMIC_RETURN`, `ATOMIC_NO_RETURN`, else `CMD_0x..`). WrRsp / RdRsp: status (`OKAY`, else `ERR_0x..`) and, in brackets, the command of the request it answers. Credit lines: which credits and how many, e.g. `Req +1` |
| `Address` | request address, hex. Responses repeat the address of their request |
| `Bytes` | request size in bytes = (`ReqLen`+1) × 4 |
| `Beats` | number of 64-byte data beats (`-` = no data) |
| `P` | UPLI port number. `0`..`3` with 4 ports per station |
| `VC` | which credit the transaction used: `pool` = shared pool credit, `vc<n>` = credit of virtual channel *n*. |
| `CrdLeft` | credits the **sender** has left after this transaction, per channel: `Req` = request credits, `Dat` = OrigData credits, `WrRsp`, `RdRsp`. On a credit line: the balance after the new credits were added |
| `Lat(ns)` | responses only: time from the Request to the response's last beat, on this link |
| `Data (hex)` | the data, 4 dwords per line, DW0 (lowest address) first. `(D0)` marks the first line of beat 0; a 64-byte beat takes 4 lines. Write data lines end with `be=` and the 16 byte enables of the 16 bytes on that line (bit 0 = first byte) |

#### Credits

Every Request, every write data beat, every WrRsp and every read data beat uses one credit of its
channel; credit lines add credits back. Read `CrdLeft` as a running balance:

- `CreditInit  Req +2  ... Req:2` : the completer gave the originator 2 Request credits at start-up;
  the originator now holds 2.
- `Request ... Req:1` : the originator sent a Request and has 1 left.
- `CreditRet  Req +1  ... Req:2` : the completer took the Request and gave the credit back.

A channel whose balance reaches 0 and has no `CreditRet` after it is stalled: the sender is waiting
for credits.

#### Problems

A line starting with `**` under an entry reports a problem with that entry
(`grep -F '**' acc*.log` lists them all):

| Text | Meaning |
|---|---|
| `NO CREDIT` | sent while the sender had no credit left on that channel |
| `DUPLICATE TAG` | request uses a tag that is still waiting for its response |
| `NO MATCHING REQUEST` | response whose tag matches no outstanding request on this link |
| `WRONG RESPONSE TYPE` | WrRsp for a Read / AtomicR, or RdRsp for anything else |
| `BEAT COUNT` | read response had a different number of beats than `RdRspNumBeats` |
| `BEAT ORDER` | `OrigDataOffset` / `RdRspOffset` does not count 0, 1, 2, ... |
| `LAST EARLY` / `LAST MISSING` | `Last` came before all beats, or not on the final beat |
| `DATA ERROR` | `OrigDataError` / `RdRspDataError` set |
| `STATUS` | response status not OKAY |
| `INCOMPLETE` | test ended in the middle of the data beats |

#### Summary

At the end of the file each link has a summary box: number of requests per command, write data
beats, WrRsp and RdRsp counts, read and write latency (min / avg / max), a credit table (initial
credits and credits left at the end, per channel / port / VC), the requests that never got a
response (tag, command, address, time sent), and the number of problems. After a clean test,
`Outstanding` is `none` and every channel's credits left equal its initial credits. When a link
has outstanding requests or problems, the main sim log also gets a `UPLI_TRACE` message for it.

#### Useful commands

```bash
grep ' TX ' acc00A_s0_origAPP.log     # what A's application sends
grep -v Credit acc00A_s0_origAPP.log  # traffic only, no credit lines
grep ' 01a ' acc*.log                  # follow tag 0x01a through every hop
grep -F '**' acc*.log                  # every problem
grep -A20 'Summary' acc*.log           # the summaries
```

#### How it is built

`ualink_upli_env/ualink_upli_txn_logger.sv` is a passive `uvm_subscriber`. `ualink_station_env`
creates two per station (`trace_app` for link 0, `trace_tl` for link 1) and connects each to its link's
originator monitor (`orig_monitor.orig_mon_ap`), which samples all eight channels of the link.
No driver or monitor behaviour changes.

### DL Flit log <!-- [dl-log] -->

Every run also writes a text log of all DL Flits, next to the transaction log. It is always on and
always complete: every flit, NOP Flits too, with its payload. There is no switch.

| File | What you see |
|---|---|
| `dl_from_acc00A_s0p0.log` | the DL Flits from DL-A to DL-B on station 0, port 0, and the link state of both ends |
| `dl_from_acc00B_s0p0.log` | the DL Flits from DL-B to DL-A on station 0, port 0, and the link state of both ends |
| `..._s<station>p<port>.log` | the same for each other port |

The columns follow a PCIe link log. One entry per 640-byte DL Flit, in the order of sending: start and end
time, `Payload` / `Replay` / `NOP`, full sequence number, header (`Explicit`, `Ack`, `ReplayReq`) with
its number, the raw headers in row `(H)`, the payload in rows `(D)` with 4 dwords each, the CRC, and
the status (`ACCEPTED`, `OK`, `CRC ERROR`, `DROPPED`, `LOST`). The TL Flit numbers are the `FLIT`
numbers of `tl_from_acc<ID>_s<station>p<port>.log`, which has the TL FLITs of the same port. Each file starts with a HOW TO READ block and ends with a
summary. Example, a CRC error and its replay:

```
              Start           End             Seq            Ack/                          Flit Header, Segment Headers 0-4 (H)
Dir        Time(ns)      Time(ns)  Type       Num  Header     Req  TL Flits    Seg Idx     Data (D)       (all values in hex)   CRC         Status
------------------------------------------------------------------------------------------------------------------------------------------------------
A->B        550.400       566.400  NOP          4  Ack          5                      (H) 402c00   00 00 00 00 00              0x8a6e7fe3  OK
A->B        556.800       572.800  Payload      5  Ack          5  6                   (H) 502d00   00 00 00 00 10              0x5e529f1f  CRC ERROR
                                                                   6             4   0 (D) 00010000 00000000 00000000 00000000
                                                                   6             4   4 (D) 00000000 00000000 00000000 00000000
                                                                   6             4   8 (D) 00000000 00000000 00000000 00000000
                                                                   6             4  12 (D) 00000000 00000000 00000000 00000000
     ** CRC ERROR: byte 482 sent 00 received 10

A->B        601.600       617.600  NOP          5  Ack          5                      (H) 402d00   00 00 00 00 00              0x9db5a07e  OK
A->B        608.000       624.000  Replay       5  Explicit     -  6                   (H) 300500   00 00 00 00 10              0x52ec16cc  ACCEPTED
                                                                   6             4   0 (D) 00010000 00000000 00000000 00000000
                                                                   6             4   4 (D) 00000000 00000000 00000000 00000000
                                                                   6             4   8 (D) 00000000 00000000 00000000 00000000
                                                                   6             4  12 (D) 00000000 00000000 00000000 00000000
     -- first sent at 556.800 ns
```

```bash
grep -v NOP dl_from_acc00A_s0p0.log     # no NOP Flits
grep -F '**' dl_*.log                   # every problem on the link
make run UVM_TEST=ualink_tl_flit_test SIM_ARGS=+DL_CORRUPT_FLIT=5    # the example above
```

`Data_Link_Layer/ualink_dl_env/ualink_dl_flit_logger.sv` only listens: to the DL transmitter, the output of the
link, the accepted flits of the receiver and `link_status_ap`. `ualink_upli_basic_env` creates one per
port and direction (`dl_log_a2b`, `dl_log_b2a` for station 0, port 0).

### Parity <!-- [parity] -->

All 20 parity signals of the interface are driven and checked (spec tables 2-2, 2-8, 2-11
and 2-14, RAS rules in 3.1). Parity is even: a group and its parity bit
together hold an even number of ones.

| Signal | Covers | Checked |
|---|---|---|
| `req_vld_parity`, `orig_data_vld_parity`, `wr_rsp_vld_parity`, `rd_rsp_vld_parity` | the channel's `*Vld` | every clock |
| `*_credit_vld_parity` (4 signals) | the 4 `*CreditVld` bits | every clock |
| `*_credit_parity` (4 signals) | `*CreditPool` and VC and Num of all four ports | when a `*CreditVld` bit is 1 |
| `req_addr_parity` | `ReqAddr` | with `ReqVld` |
| `req_parity` | `ReqTag`, `ReqLen`, `ReqAttr`, `ReqCmd`, `ReqMetaData`, `ReqVC`, `ReqSrcPhysAccID`, `ReqDstPhysAccID`, `ReqPortID`, `ReqNumBeats` | with `ReqVld` |
| `orig_data_parity[7:0]`, `rd_rsp_data_parity[7:0]` | bit *i* covers data bits `64*i+63 : 64*i`, also bytes that are masked or not read | with the beat |
| `orig_data_byte_en_parity` | `OrigDataByteEn` | with the beat |
| `orig_data_fields_parity` | `OrigDataLast`, `OrigDataError`, `OrigDataOffset`, `OrigDataPortID`, `OrigDataVC` | with the beat |
| `wr_rsp_parity` | `WrRspTag`, `WrRspStatus`, `WrRspSrcPhysAccID`, `WrRspDstPhysAccID`, `WrRspPortID`, `WrRspVC` | with `WrRspVld` |
| `rd_rsp_parity` | `RdRspTag`, `RdRspStatus`, `RdRspOffset`, `RdRspLast`, `RdRspNumBeats`, `RdRspVC`, `RdRspSrcPhysAccID`, `RdRspDstPhysAccID`, `RdRspPortID`, `RdRspDataError` | with the beat |

The spec's lists leave out `ReqPool`, `WrRspPool`, `RdRspPool`, `OrigDataPool`, `ReqASI` and the
AuthTags, so no parity signal protects them.

The agent that **receives** a signal checks it; an error is a `uvm_error` with ID `UPLI_PARITY` that
names the signal and the agent (`grep UPLI_PARITY` the sim log). What happens next follows spec 3.1:

- **Data Error** (`OrigDataParity`, `OrigDataByteEnParity`, `RdRspDataParity`): the beat is passed on
  as poisoned. The next hop drives it with `OrigDataError` / `RdRspDataError` = 1 on that beat only,
  and with good parity.
- **Control Error** (all others): the beat or credit is dropped and the agent goes into Drop Mode.
  It discards everything it receives and sends no new beat, on all channels and ports, until reset.
  Each agent has its own Drop Mode; the TL's originator and completer do not share one, and Isolation
  Mode is not modelled.

`cfg.parity_check = 0` turns the checks of an agent off (for a peer that drives no parity),
`cfg.parity_drop_mode = 0` only reports control errors. To inject an error, set
`cfg.parity_err_inj[<signal>] = n` in the config of the **sending** agent: the *n*-th beat (or credit
release) from then on goes out with that parity signal inverted, once. Example:
`m_cfg.orig_cfg[0].parity_err_inj[UPLI_PAR_REQ_ADDR] = 1;` (names in `ualink_upli_enum_pkg.sv`).

### Callbacks and error injectors <!-- [callback] -->

UPLI and DL have UVM callbacks, so a test can look at, change or drop what passes through, without a
factory override and without a change in the VIP. Extend the callback class of the layer, override the
hooks you need, and add the object to one component:

| Layer | Callback class | Add it with | Hooks |
|---|---|---|---|
| UPLI | `ualink_upli_callback` | `ualink_upli_orig_drv_cbs::add(agent.orig_driver, cb)`, `ualink_upli_comp_drv_cbs::add(agent.comp_driver, cb)` | sending: `pre_queue` (can drop), `pre_drive`, `pre_data_beat`, `pre_parity`, `pre_credit`, `post_drive`; receiving: `post_receive` (can drop) |
| UPLI | `ualink_upli_callback` | `ualink_upli_orig_mon_cbs::add(agent.orig_monitor, cb)`, `ualink_upli_comp_mon_cbs::add(agent.comp_monitor, cb)` | `post_monitor`, only to observe |
| DL | `ualink_dl_callback` | `ualink_dl_cbs::add(m_env.dl_a, cb)` | `pre_send_flit`, `pre_receive_flit`, `pre_deliver_tl_flit` (all can drop), `link_changed` |

The error injectors are ready-made callbacks. Choose a `kind`, then arm the `trigger`:

```systemverilog
ualink_dl_err_injector inj = ualink_dl_err_injector::type_id::create("inj");
ualink_dl_cbs::add(m_env.dl_a, inj);
inj.kind = UALINK_DL_INJ_CRC;
inj.trigger.arm(2, 3);        // the 2nd, 3rd and 4th payload flit from now on
inj.trigger.arm_rate(20);     // or 20 of 1000, until inj.trigger.disarm()
```

| Injector | Kinds |
|---|---|
| `ualink_upli_err_injector` (`UPLI_INJ_*`) | `PARITY`, `POISON`, `DATA_BIT`, `BAD_OFFSET`, `NO_LAST`, `BAD_STATUS`, `BAD_TAG`, `DROP`, `LOSE_CREDIT`, `EXTRA_CREDIT` |
| `ualink_dl_err_injector` (`UALINK_DL_INJ_*`) | `CRC`, `DROP`, `BAD_SEQ`, `BAD_OP`, `TL_FLIT_BIT` |

- The other fields of an injector (`beat_no`, `bit_no`, `status`, `tag_xor`, `sel`, ...) give the details;
  they are explained in its file. `trigger.n_hit` counts the errors sent, and each one is logged with ID
  `UPLI_INJ` or `DL_INJ`.
- UPLI parity is calculated after the hooks, so only `UPLI_INJ_PARITY` gives a parity error.
  `cfg.parity_err_inj` still works.
- The DL hooks are outside the DL's own checkers: an injected error is an error on the line.
- `make regress_inj` sends every kind once and checks that it is detected, or repaired by the DL. The VIP
  has no check for UPLI credits that are lost or too many, so those two runs only look at the counters.

### Functional coverage <!-- [cov] -->

The coverage is always collected. The runs of one `make` command add up in `simv.vdb`, so give all targets
together (`-k`: the report is made even when a test failed):

```
make -k clean regress regress_dl_err regress_inj cov
```

Open `cov_report/dashboard.html`, or read `cov_report/grpinfo.txt`.

| Class | What it covers |
|---|---|
| `ualink_upli_coverage` | one UPLI link: handshake, reset, port turns, Requests, responses, credits, parity, poison, Drop Mode. `cov_app` and `cov_tl` in every `ualink_station_env` |
| `ualink_system_coverage` | stations, ports, lane rate, and which accelerators have Requests waiting at the same time. `m_env.cov` |
| `ualink_upli_err_injector` | which errors were really injected |
| `ualink_dl_coverage`, `ualink_dl_llr_coverage` | DL Flits and replay, see `Data_Link_Layer/README.md` |

- The coverpoints have the names of the sheet "Coverage bins" of the feature list. A UPLI bin counts as
  hit when it was hit on any link. `cp_wr_beats`, `cp_use_ch` and `cp_ret_ch` are only there for a cross.
- 378 of the 480 planned UPLI bins are in the code. The other 102 belong to features that the VIP does
  not have yet, so no test could hit them: single-beat Read Response, the signals new in v2.0, Read while
  write data is sent, atomic operation on the memory, vendor defined commands, Strict Ordering, watchdog
  timer, Isolation Mode, authentication, in-network commands, end to end check of VC and ASI, response
  delay. Add them together with the feature.
- `cp_illegal` counts broken rules. Only an error test should hit it.
- The TL has no functional coverage yet.

### Viewing waveforms <!-- [wave-guide] -->

From the repo root:

```bash
make -C tests/tb_ualink_upli_back_to_back_sys/sim fsdb UVM_TEST=upli_p2p_test
cd tests/tb_ualink_upli_back_to_back_sys/sim
verdi -ssf upli.fsdb -dbdir simv.daidir &     # after make fsdb
dve -vpd upli.vpd &                           # after make vpd
```

`upli_p2p_test` is the easiest to read: one Read (`req_cmd` 0x03) and one 2-beat Write
(`req_cmd` 0x28) go from A to B, and the responses come back.

#### Which interface to open

All are under `ualink_upli_top`:

| Link | Interface | Originator → Completer | What you see |
|---|---|---|---|
| **A0** | `upli_if.upli_orignator_interface[0]` | A app → TL-A | A's requests leaving, and their responses. **Start here** |
| **B1** | `upli_if_b.upli_orignator_interface[1]` | TL-B → B app | A's requests reaching B, and B's responses |
| B0 | `upli_if_b.upli_orignator_interface[0]` | B app → TL-B | B's requests leaving, and their responses |
| A1 | `upli_if.upli_orignator_interface[1]` | TL-A → A app | B's requests reaching A, and A's responses |

"orignator" is how the code spells it. `upli_completer_interface[n]` is wired to
`upli_orignator_interface[n]` and carries the same signals, so one of the two is enough.
In `upli_p2p_test` only A sends requests, so B0 and A1 show the handshake and
`*_credit_init_done` but no credits, requests or responses. Use `upli_b2a_test` or
`upli_bidir_test` to see traffic there.

#### Signal directions

The same on every link:

| Group | Main signals | Direction |
|---|---|---|
| Clock and reset | `upli_clk`, `upli_resetn` | from the top |
| Handshake | `orig_clk_req`, `orig_clk_ack` | Originator → Completer |
| Handshake | `comp_clk_req`, `comp_clk_ack` | Completer → Originator |
| Request | `req_valid`, `req_cmd`, `req_addr`, `req_tag` | Originator → Completer |
| Write data | `orig_data_vld`, `orig_data`, `orig_data_byte_en`, `orig_data_offset`, `orig_data_last` | Originator → Completer |
| Write response | `wr_rsp_vld`, `wr_rsp_tag`, `wr_rsp_status` | Completer → Originator |
| Read response | `rd_rsp_vld`, `rd_rsp_data`, `rd_rsp_tag`, `rd_rsp_status`, `rd_rsp_last` | Completer → Originator |
| Request and write data credits | `req_credit_*`, `orig_data_credit_*` | Completer → Originator |
| Response credits | `wr_rsp_credit_*`, `rd_rsp_credit_*` | Originator → Completer |

Credits flow against their channel: the receiver of the beats gives them to the sender.

#### Order to follow

1. `upli_resetn` goes high.
2. Handshake: `orig_clk_req` and `comp_clk_req`, then `comp_clk_ack` and `orig_clk_ack`.
3. Initial credits: `*_credit_vld`, then `*_credit_init_done` goes high and stays high.
4. `req_valid`. For a Write, `orig_data_vld` goes high in the same clock.
5. `rd_rsp_vld` for a Read, `wr_rsp_vld` for a Write. Use the tag to match a response to its request.
6. `*_credit_vld` pulses again as each receiver gives its credits back.

To follow one request from A to B and back, look for its tag on A0 (`req_tag`), B1 (`req_tag`),
B1 (`rd_rsp_tag` / `wr_rsp_tag`), then A0 (`rd_rsp_tag` / `wr_rsp_tag`).

#### Reading tips

- Count clocks, not pulses: `req_valid` stays high when two requests are sent back to back, and each
  clock with it high is one request. The same goes for every `*_vld` signal.
- Signals change 1 ns after the clock edge and are sampled at the next one, so the transaction log
  shows a beat 9 ns after it appears in the waveform (wave 166 ns, log 175 ns).

---

## 5. Available tests

| Test | Sequence | Checks |
|---|---|---|
| `ualink_upli_base_test` | none | env builds; prints the UVM topology. Base class for all tests |
| `upli_hndshk_test` | `upli_hndshk_seq` (one 64-byte Read) | handshake on links 0 and 1; `ReqVld` seen on link 0 |
| `upli_wr_test` | `upli_wr_seq` (one 128-byte, 2-beat Write) | handshake; `ReqCmd`=Write; OrigData beat 0 with `ReqVld`; offsets 0,1; `Last`; TL side sees the same data |
| `upli_rd_wr_test` | `upli_hndshk_seq` + `upli_wr_seq` | one Read and one Write from A's application reach TL-A on link A0 |
| `upli_p2p_test` | `upli_hndshk_seq` + `upli_wr_seq` | A's Read and Write reach B's application; B's RdRsp (1 beat) and WrRsp come back to A with matching tags and status OKAY |
| `upli_credit_return_test` | `upli_hndshk_seq` + `upli_wr_seq` | 16 Reads + 16 Writes A → B → A with only 2 Request credits per link (`+NUM_PAIRS=<n>`); passes only if every agent returns its credits |
| `upli_credit_stall_test` | `upli_one_req_seq` | Requests that wait for credits on link A0: first all 4 Request credits are used up, then the OrigData credits left do not cover the next 3-beat Write. No request may go out for `+STALL_CLKS=<n>` clocks (default 100, 20..500); after the credits come back everything must complete. `+NO_STALL=1` holds nothing back: that run must FAIL with `UPLI_CREDIT_STALL` errors <!-- [credit-stall] --> |
| `upli_mem_wr_rd_test` | `upli_mem_wr_seq` + `upli_mem_rd_seq` | Writes A → B, reads them back, checks every byte against B's memory model; partial byte-enable overwrites keep the old bytes; a never-written block reads as the fill value (`+NUM_PAIRS=<n>`, default 8) <!-- [mem-model] --> |
| `upli_sb_rand_test` | `upli_sb_rand_seq` | Random Writes/Reads A → B → A over a 1 KB window (overlapping, partial byte enables, 1..4 beats, many outstanding); all data checked by the scoreboard (`+NUM_TXNS=<n>`, default 64). `+SB_CORRUPT=1` changes one byte of B's memory behind the scoreboard: that run must FAIL with `UPLI_SB` errors <!-- [upli-sb] --> |
| `upli_credit_init_test` | `upli_sb_rand_seq` with a random VC per request | On links A0 and B1, for all four channels: no beat before `*CreditInitDone` was high for 2 clocks, and every Pool credit comes back with the VC of the beat that used it (`+NUM_TXNS=<n>`, default 64). `+NO_INIT_WAIT=1` turns the wait off: that run must FAIL with `UPLI_CREDIT_INIT` errors <!-- [credit-init] --> |
| `upli_parity_test` | `upli_sb_rand_seq`, then `upli_mem_wr_seq` + `upli_mem_rd_seq` | Clean random traffic without a parity error, then each of the 20 parity signals is inverted once: exactly one `UPLI_PARITY` error, for that signal, from the agent receiving it; a data or byte enable error poisons only its own beat. The provoked errors are printed as UVM_INFO, so a pass is still `UVM_ERROR : 0` <!-- [parity] --> |
| `upli_parity_drop_test` | `upli_mem_wr_seq` + `upli_mem_rd_seq` | One control parity error on link A0 puts the receiving agent in Drop Mode: nothing of the next Write and Read gets through (`+PARITY_SIG=<n>` picks the signal, default 2 = `ReqParity`) <!-- [parity] --> |
| `upli_spec_rules_test` | `upli_one_req_seq` | Reads at chosen addresses and lengths with the number of RdRsp beats worked out by hand from spec 2.8; AtomicR/AtomicNR; a Write Message of every type (spec table 2-7) with 1..4 beats, each followed by a Read; on links A0 and B1 all AuthTags are 0 and every data beat is there <!-- [spec-fix] --> |
| `upli_vc_credit_test` | `upli_sb_rand_seq` with random VC and credit kind | Random traffic on Pool and VC credits, half of the Reads at any DW address. B's responses have VC credits only; A's link has so few of both kinds that a RdRsp has to mix them. Every beat has a credit of the kind it names, and that credit comes back (`+NUM_TXNS=<n>`, default 64) <!-- [spec-fix] --> |
| `upli_b2a_test` | `upli_sb_rand_seq` on B's originator | Only B sends: random Writes/Reads B → A → B over links B0 and A1, answered from A's memory. Data checked by scoreboard `sb_b2a`, credits on both links by `upli_credit_init_checker`; nothing goes from A to B and B's memory stays empty (`+NUM_TXNS=<n>`, default 64, 16..2000). `+SB_CORRUPT=1` changes one byte of A's memory: that run must FAIL with `UPLI_SB` errors <!-- [b2a] --> |
| `upli_bidir_test` | `upli_sb_rand_seq` on A's and B's originator | A and B send at the same time, with the same tags and addresses in both directions, so a transaction that goes the wrong way gives wrong data. Both scoreboards and all four links are checked, and that the two directions overlapped in time (plusargs as `upli_b2a_test`) <!-- [b2a] --> |
| `ualink_tl_flit_test` | `upli_mem_wr_seq` + `upli_mem_rd_seq` | 64-byte Write and Read at 0x1000, A → B and B → A: number and every bit of the FLITs <!-- [tl-flit] --> |
| `ualink_tl_bidir_rand_test` | `upli_sb_rand_seq` on both sides | random traffic in both directions at once with few TL credits; all credits back at the end (`+NUM_TXNS=<n>`, default 200). `+TL_CORRUPT_FLIT=<n> +TL_CORRUPT_BIT=<b>`, `+TL_DROP_FLIT=<n>` and `+TL_DROP_CREDIT=1` must make it FAIL (inverting a data byte whose byte enable is 0 does no harm) |
| `ualink_sys_config_test` | `upli_sb_rand_seq` | `ualink_system_config` accepts the default setup and rejects wrong or not yet implemented values; then random traffic A → B with other accelerator IDs, 1 station of 2 ports, 100G lanes, a longer link A → B and CRC errors only from B to A <!-- [sys-cfg] --> |
| `ualink_multi_port_test` | `upli_sb_rand_seq` on every port | Random Writes and Reads on all 8 ports of both accelerators at once (`+NUM_TXNS=<n>` per port, default 32). Every Request is answered, every port carried its share, and the bursts of different ports overlapped on UPLI. `+NUM_STATIONS=<n> +NUM_PORTS=<n>` for another setup. `+WRONG_PORT=1` sends the traffic of one port to regions of another: that run must FAIL with `PORT OF REGION` errors <!-- [ports] --> |
| `ualink_tl_control_codec_test`, `ualink_tl_data_codec_test` | none | fields against the bit positions of the spec tables; half-flits, byte enable placement, poison |
| `ualink_tl_rx_unpack_test` | none | hand-made FLITs: several fields per control half, swapped last half, messages, poison (spec tables 5-13, 5-14), illegal FLITs |
| `ualink_tl_adapter_test` | none | every UPLI field survives UPLI → FLITs → UPLI, for all commands |
| `ualink_tl_flow_control_test` | none | credit limits per class, Pool and VC, returns, reset, random soak, lost and surplus credits |
| `ualink_tl_tx_pack_test` | none | TX packer |
| `upli_err_inj_test`, `ualink_dl_err_inj_test` | `upli_sb_rand_seq` | Clean traffic, one error chosen by `+INJ=<name>`, then clean traffic again if the link survives it. The VIP must report exactly what is expected (names: `UPLI_INJ`, `DL_INJ` in the Makefile) <!-- [callback] --> |

---

## 6. Writing a new test

A test needs three things: a **sequence** (what to send), a **test** (config + which sequence),
and two **include lines** in the test package. No transaction class or Makefile change is needed.

### Step 1 — Sequence

Create `tests/tb_ualink_upli_back_to_back_sys/test/upli_my_seq.sv`:

```systemverilog
`ifndef UPLI_MY_SEQ_SV
`define UPLI_MY_SEQ_SV

class upli_my_seq extends uvm_sequence #(ualink_upli_orignator_transaction);
  `uvm_object_utils(upli_my_seq)

  int unsigned num_reqs = 2;

  function new(string name = "upli_my_seq");
    super.new(name);
  endfunction

  virtual task body();
    repeat (num_reqs) begin
      req = ualink_upli_orignator_transaction::type_id::create("req");
      start_item(req);
      if (!req.randomize() with {
            req_vld       == 1;
            req_cmd       == UPLI_CMD_READ;   // see ualink_upli_enum_pkg
            req_port_id   == 0;               // 0..3, the test gives credits per port
            req_vc        == 0;
            req_pool      == 1;               // 0 needs max_number_of_vc_*_credit
            req_addr[5:0] == 6'd0;            // 64-byte aligned: 1 RdRsp beat [spec-fix]
            req_len       == 6'd15;           // DWs = value+1 -> 64 bytes
            req_num_beats == 0;               // reads carry no OrigData
            orig_data.size()         == 0;
            orig_data_byte_en.size() == 0;
          })
        `uvm_fatal(get_type_name(), "randomization failed")
      finish_item(req);
    end
  endtask
endclass

`endif
```

For a **Write** use `UPLI_CMD_WRITE`, set `req_num_beats` = beats−1, `req_len` = beats×16−1,
keep the whole request inside one 256-byte block (the scoreboard reports `256-BYTE BOUNDARY`
otherwise), and give `orig_data` and `orig_data_byte_en`
one entry per beat — see `upli_wr_seq.sv`.

| Command | `req_cmd` | Data beats |
|---|---|---|
| Read | `UPLI_CMD_READ` (0x03) | 0 |
| Write | `UPLI_CMD_WRITE` (0x28) | 1–4 |
| Write Full | `UPLI_CMD_WRITE_FULL` (0x29) | 1–4 |
| Write Message | `UPLI_CMD_WRITE_MESSAGE` (0x2A) | 1–4 |
| Atomic (return / no return) | `UPLI_CMD_ATOMIC_RETURN` (0x30) / `UPLI_CMD_ATOMIC_NO_RETURN` (0x32) | operands |

### Step 2 — Test

Create `tests/tb_ualink_upli_back_to_back_sys/test/upli_my_test.sv`:

```systemverilog
`ifndef UPLI_MY_TEST_SV
`define UPLI_MY_TEST_SV

class upli_my_test extends ualink_upli_base_test;
  `uvm_component_utils(upli_my_test)

  function new(string name = "upli_my_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    // Credits TL-A's completer (link A0) releases on port 0. For all ports of a station at
    // once: m_sys_cfg.acc_cfg[a].station_cfg[s].set_traffic(4, 8, 4, 8)
    // Without credits the originator never sends anything.
    m_tl_cfg.comp_cfg[0].max_number_of_pool_request_cmd_credit[0] = 4;
    m_tl_cfg.comp_cfg[0].max_number_of_pool_orig_data_credit[0]   = 8;
    // Response credits A's originator gives TL-A (only needed if responses come back)
    m_cfg.orig_cfg[0].max_number_of_pool_wr_rsp_credit[0] = 4;
    m_cfg.orig_cfg[0].max_number_of_pool_rd_rsp_credit[0] = 8;
  endfunction

  virtual task run_phase(uvm_phase phase);
    upli_my_seq seq;
    phase.raise_objection(this);
    seq = upli_my_seq::type_id::create("seq");
    seq.start(m_env.upli_env.upli_orignator_agent[0].orig_sequencer);
    #1us;                         // let the driver put the requests on the wire
    phase.drop_objection(this);
  endtask
endclass

`endif
```

Notes:

- `finish_item` returns when the driver has **queued** the item, not when it is on the wire,
  so keep the objection raised for a while after the sequence ends (or wait on a signal, as
  `upli_hndshk_test` does).
- Sequencer paths:
  - A application originator (link A0): `m_env.upli_env.upli_orignator_agent[0].orig_sequencer`
  - B application originator (link B0): `m_env.upli_env_b.upli_orignator_agent[0].orig_sequencer`
  - The TL sequencers are busy with the forwarding sequences; don't start test sequences on them.
- Responses that reach A's application: connect a `uvm_tlm_analysis_fifo` to
  `m_env.upli_env.upli_orignator_agent[0].orig_driver.rsp_out_ap` (see `upli_p2p_test.sv`).
- Interfaces for checks in the test:
  `m_cfg.upli_vif.get_orignator_if(0)` / `m_cfg.upli_vif.get_completer_if(0)`.

### Step 3 — Include the files

In `tests/tb_ualink_upli_back_to_back_sys/pkg/ualink_upli_env_pkg.sv`, after the base test:

```systemverilog
  `include "ualink_upli_base_test.sv"
  `include "upli_my_seq.sv"
  `include "upli_my_test.sv"
```

### Step 4 — Run

```bash
make -C tests/tb_ualink_upli_back_to_back_sys/sim clean comp
make -C tests/tb_ualink_upli_back_to_back_sys/sim run UVM_TEST=upli_my_test VERBOSITY=UVM_MEDIUM
```

---

## 7. Configuration

### The setup: `ualink_system_config` <!-- [sys-cfg] -->

One object describes the whole setup, and `ualink_upli_basic_env` builds what it says:

```
ualink_system_config                 topology, sizes, speed
└── acc_cfg[a]  ualink_device_config       one per accelerator: kind, acc_id, impl
    └── station_cfg[s]  ualink_station_config    app_cfg, tl_upli_cfg: UPLI configs of both sides
        └── port_cfg[p]  ualink_port_config          tl_cfg, dl_cfg, link_delay, corrupt_rate, corrupt_nth
```

| Field (`ualink_system_config`) | Default | Meaning | Works today |
|---|---|---|---|
| `topology` | `UALINK_DIRECT` | direct link, or `UALINK_SWITCHED` | direct |
| `num_accelerators` | 2 | direct: exactly 2 | 2 |
| `num_stations` | 2 | stations per accelerator | 1 or 2; more with `+define+UALINK_MAX_STN=<n>` when compiling |
| `bif_mode` | `UPLI_BIF_X1_4` | 1 (`X4_1`), 2 (`X2_2`) or 4 (`X1_4`) ports per station, the same for all stations (spec 2.4) | all |
| `acc_id[a]` | `0x00A`, `0x00B` | accelerator ID of each accelerator, fixed for the run | any two different IDs |
| `lane_rate` | `UALINK_LANE_200G` | or `UALINK_LANE_100G`; sets `dl_cfg.tick_ps` of every port (spec 6.4.2.2) | both |
| `num_switches` | 0 | switched setup: 0 = one per accelerator port | 0 |
| `vpod_id[]` | all 0 | switched setup: Virtual Pod of each accelerator | no effect yet |
| `tl_passthrough` | 0 | 1 = no FLITs and no DL, as `+TL_PASSTHROUGH=1` | yes |

`impl` of a device says who plays it: `UALINK_VIP`, later also `UALINK_RTL_CORE` or `UALINK_RTL_FULL`.
A value that does not work yet, or that is wrong, stops the run at time 0 with a `SYS_CFG` fatal message
that names the field.

The defaults for `num_stations` and `bif_mode` are set by `configure_system()` of the base test. Any run can
change them: `+NUM_STATIONS=1 +NUM_PORTS=1` gives one x4 port per accelerator. <!-- [ports] -->

**Accelerator IDs.** The driver puts the IDs of the config into every Request, also when the sequence
chose others, so A always sends from 0x00A to 0x00B and B the other way round. The ID is also the index
of `m_sys_cfg.mem[]` and part of the log file names. <!-- [acc-id] -->

**Which port for which address.** All Requests to one 256-byte region must use the same port (spec 2.7.9).
`m_sys_cfg.route(addr, station, port)` gives one mapping: the regions go round all ports in turn. The VIP does
not move a Request to another port: a test starts its sequence on the sequencer of the station and sets
`req_port_id`; the scoreboard reports a region that changes its port. <!-- [ports] -->

The base test creates `m_sys_cfg`. A test changes it in two places:

```systemverilog
virtual function void configure_system();          // before the parts are created: setup and speed
  super.configure_system();
  m_sys_cfg.lane_rate    = UALINK_LANE_100G;
  m_sys_cfg.num_stations = 1;
  m_sys_cfg.acc_id       = '{10'h010, 10'h3FF};
endfunction

virtual function void build_phase(uvm_phase phase);
  super.build_phase(phase);                        // after that: single ports
  m_sys_cfg.acc_cfg[1].station_cfg[0].port_cfg[0].corrupt_rate = 50;   // CRC errors B to A
endfunction
```

The plusargs `+DL_CORRUPT_FLIT`, `+DL_CORRUPT_RATE`, `+DL_DELAY` and `+TL_PASSTHROUGH` win over the fields.

### UPLI agents

The base test creates four config objects and puts them in station 0 of A and B; those of the
other stations are in `m_sys_cfg.acc_cfg[a].station_cfg[s]`. Each is a `ualink_upli_cust_config` with
`orig_cfg[0]` (the originator agent) and `comp_cfg[0]` (the completer agent):

| Config | Used by |
|---|---|
| `m_cfg` | `upli_env` — Accelerator A application agents |
| `m_tl_cfg` | `tl_env` — TL-A agents (`tl_tx_agent` = `orig_cfg[0]`, `tl_rx_agent` = `comp_cfg[0]`) |
| `m_cfg_b` | `upli_env_b` — Accelerator B application agents |
| `m_tl_cfg_b` | `tl_env_b` — TL-B agents |

| Field (`ualink_upli_config`) | Meaning |
|---|---|
| `max_number_of_pool_request_cmd_credit[port]` | Request pool credits a completer releases |
| `max_number_of_pool_orig_data_credit[port]` | OrigData pool credits a completer releases |
| `max_number_of_pool_wr_rsp_credit[port]` | WrRsp pool credits an originator releases |
| `max_number_of_pool_rd_rsp_credit[port]` | RdRsp pool credits an originator releases (one per data beat) |
| `auto_response` | completer answers every request it receives (set on `m_cfg_b.comp_cfg[0]` for A → B) |
| `wait_credit_init_done` | sender waits for `*CreditInitDone` before its first beat (default 1). 0 breaks spec 2.6; only for negative tests <!-- [credit-init] --> |
| `credit_init_done_cycles` | clocks in a row `*CreditInitDone` must be high (default 2; a smaller value is treated as 2) |
| `parity_check` | this agent checks the parity of what it receives (default 1) <!-- [parity] --> |
| `parity_drop_mode` | a parity Control Error puts this agent in Drop Mode until reset (default 1); 0 = only report it |
| `parity_err_inj[signal]` | sending agent: *n* = invert this parity signal on the *n*-th beat from now, once (default 0) |
| `mem` | completer only: byte-addressed memory answering reads (`fill_byte`, `fill_random`, `read_byte`, `write_byte`, `clear`) <!-- [mem-model] --> |
| `bifurgation_mode` | number of ports, set by the env from `bif_mode` of the setup |
| `req_src_acc_id`, `req_dst_acc_id` | originator only: IDs put into every Request, set by the env from `acc_id[]`; -1 = as the sequence chose <!-- [acc-id] --> |
| `max_number_of_vc_*_credit[port][vc]` | VC credits released at start-up, next to the Pool credits; `*` as in the four rows for Pool credits above. Default 0. Without Pool credits, give every VC in use enough for its largest burst <!-- [spec-fix] --> |
| `auth_active` | 1 = this agent drives the AuthTag of the transaction; 0 (default) = AuthTags are 0 <!-- [spec-fix] --> |
| `*_width` | active signal widths (masked when driving) |

Defines in `ualink_upli_defines.sv`: `UPLI_MAX_*_WIDTH` (signal widths),
`UPLI_NUM_OF_ORIGINATOR` / `UPLI_NUM_OF_COMPLETER` (agents per `upli_env`, default 1),
`UPLI_NUM_OF_ORIGNATOR_IF` (link pairs per interface, 2).

## 8. Status and known limitations

| Feature | Status |
|---|---|
| Connection handshake (both directions) | Done |
| Request + OrigData initial credits, `*CreditInitDone`, every port | Done — Pool and VC credits (`upli_vc_credit_test`) <!-- [spec-fix] --> |
| Read request, Write request with OrigData beats | Done (`upli_hndshk_test`, `upli_wr_test`, `upli_rd_wr_test`) |
| Write Message, Reads across 64-byte boundaries, AuthTags 0 | Done (`upli_spec_rules_test`) <!-- [spec-fix] --> |
| Requests from B to A, and both directions at once | Done (`upli_b2a_test`, `upli_bidir_test`) <!-- [b2a] --> |
| Two accelerators (A, B) joined TL-to-TL | Done — 64-byte TL FLITs <!-- [tl-flit] --> |
| WrRsp / RdRsp credits, response driving, auto response | Done (`upli_p2p_test`) |
| Senders wait for `*CreditInitDone` (spec 2.6) | Done (`upli_credit_init_test`) — per port and channel, on originators and completers <!-- [credit-init] --> |
| Credit return after a beat is received | Done (`upli_credit_return_test`, `upli_credit_init_test`) — same port, same Pool bit and VC as the beat (also for Pool credits), up to 4 per port per cycle; `cfg.credit_return = 0` turns it off |
| Completer memory model (write then read back) | Done (`upli_mem_wr_rd_test`) — byte-addressed, per accelerator, `cfg.mem`; atomics do not change memory yet <!-- [mem-model] --> |
| Write/read data integrity scoreboard, tag / one-response checks | Done (`upli_sb_rand_test`; also active in every other test) — reference memory, RdRsp checked on the target and requester links, forwarding check, end-of-test memory compare <!-- [upli-sb] --> |
| Transaction log | Done — always written: `sim/acc<ID>_s<station>_orig<APP\|TL>.log` (see section 4) |
| DL Flit log | Done — always written: `sim/dl_from_acc<ID>_s<station>p<port>.log` (see section 4) <!-- [dl-log] --> |
| TL TX flits → TL RX decode between A and B | Done (`ualink_tl_flit_test`, `ualink_tl_bidir_rand_test`) — uncompressed fields <!-- [tl-flit] --> |
| TL flow control | Done (`ualink_tl_flow_control_test`) — Pool and VC credits; no Shared Data Buffer mode |
| Compressed fields, vendor defined commands, several fields per control half on TX, authentication, PL | Not yet |
| DL below each TL, with link level replay | Done — in every test, `make regress_dl_err` for CRC errors <!-- [dl] --> |
| Parity generation and checking | Done (`upli_parity_test`, `upli_parity_drop_test`) — all 20 signals, data poisoning, Drop Mode per agent; no Isolation Mode <!-- [parity] --> |
| Functional coverage of UPLI and DL | Partial — `make cov`; no covergroups in the TL yet <!-- [cov] --> |
| UVM callbacks and error injectors in UPLI and DL | Done (`make regress_inj`) <!-- [callback] --> |
| Setup from one config object (`ualink_system_config`) | Partial (`ualink_sys_config_test`) — 2 accelerators, stations, ports, IDs, 200G or 100G lanes; switches and RTL are rejected <!-- [sys-cfg] --> |
| 1, 2 or 4 ports per station (X4_1 / X2_2 / X1_4), TDM | Done (`ualink_multi_port_test`) — a checker on every link reports a port that is used out of its turn (`UPLI_TDM`) <!-- [ports] --> |
| 2 stations per accelerator with one shared memory | Done (`ualink_multi_port_test`) <!-- [ports] --> |
| Fixed accelerator IDs | Done — checked in every test by the scoreboard <!-- [acc-id] --> |

Other known issues:

- Credits are returned as soon as a beat is received (no back-pressure model yet). <!-- [credit-ret] -->
- `ualink_upli_env` connects every originator agent to interface 0 and every completer agent to
  interface 1, so more than one agent of each type is not supported yet.
- The DL has a queue in front of it, because the TL cannot be stalled during a replay. <!-- [dl] -->

## 9. Reference

- UALink 200 Rev 1.0 Specification — Chapter 2 (UPLI), Chapter 4 (reset and connection),
  Chapter 5 (Transaction Layer)
- `doc/UALink_VIP_Architecture.pdf`
