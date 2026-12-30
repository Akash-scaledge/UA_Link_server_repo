---
name: ualink-upli-vip
description: Project context for the UALink UPLI UVM VIP (git-scaledge/UALINK). Use whenever working on this VIP — its agents, TL env, A-to-B peer-to-peer testbench, tests, Makefile, waveforms, or next tasks.
---

# UALink UPLI VIP — project guide

A UVM verification IP for the **UALink Protocol Level Interface (UPLI)** between an accelerator
and the UALink Transaction Layer (TL), per the **UALink 200 Rev 1.0** spec: Chapter 2 (UPLI),
Chapter 4 (reset and connection), Chapter 5 (TL). Team focus: **UPLI → TL transactions**.
Prefer functionality first; cycle-level spec timing is secondary unless asked.

## 1. Where things are

| What | Where |
|---|---|
| Official repo (work happens here) | `git@github.com:git-scaledge/UALINK.git`, work branch `akash/hndshk` |
| Reference mirror Claude can read/write | `Akash-scaledge/UA_Link_server_repo`, branch `moba_12/18` (kept in sync with the official repo; the official repo cannot be shared with Claude) |
| Simulator | VCS Q-2020.03, UVM 1.1c, Verdi Q-2020.03, DVE |
| Server shell | **csh/tcsh** — no bash heredocs (`<<'EOF'`); run scripts with `bash script.sh`; create small files with `printf` |
| Spec | `UALink200_Specification_v1.0_Evaluation_Copy.pdf` (project knowledge) |

## 2. Repository layout

```
UALINK/
├── README.md                              full user guide (keep it updated)
├── ualink_include/define/ualink_upli_defines.sv   widths, UPLI_NUM_OF_* counts
├── ualink_include/interface/              originator / completer / top UPLI interfaces
├── ualink_include/package/                ualink_upli_pkg, ualink_upli_enum_pkg, ualink_tl_pkg
├── src/                                   transactions + configs
│   ├── ualink_upli_transaction.svh        base item: all 4 channels + credit fields
│   ├── ualink_upli_orignator_transaction.sv / ualink_upli_completer_transaction.sv
│   ├── ualink_upli_config.sv              per-agent config (credits, widths, auto_response)
│   └── ualink_upli_env_config.sv          upli_vif + orig_cfg[] + comp_cfg[]
├── ualink_upli_orignator_agent/           agent, driver, monitor, sequencer, *_common
├── ualink_upli_completer_agent/           agent, driver, monitor, sequencer, *_common
├── ualink_upli_env/ualink_upli_env.sv
├── Transaction_Layer/ualink_tl_env/       tl_rx_agent (completer), tl_tx_agent (originator), tx_transactor
├── Transaction_Layer/ualink_tl_tx_flit_transactor/   UPLI -> TL flits (has known bugs, see §8)
└── tests/tb_ualink_upli_back_to_back_sys/
    ├── top/ualink_upli_top.sv             clock, sync reset, upli_if + upli_if_b, run_test
    ├── hdl/ualink_upli_hdl_wrapper.sv     orig[i] <-> comp[i] wiring
    ├── pkg/ualink_upli_env_pkg.sv         includes env, sequences, tests (order matters)
    ├── env/                               basic env, cust config, ualink_p2p_fwd_seqs.sv
    ├── test/                              tests + sequences
    └── sim/Makefile
```

Spelling in the code is **"orignator"** (sic) in most file/class names; the driver/agent classes
use `ualink_upli_originator_*`. Match whatever the file already uses.

## 3. Architecture (peer-to-peer, two accelerators)

```
 ualink_upli_top: upli_if (A, config_db "upli_vif"), upli_if_b (B, "upli_vif_b")
                  each with 2 link pairs: upli_orignator_interface[0..1] <-> upli_completer_interface[0..1]

 uvm_test_top.m_env (ualink_upli_basic_env)
   upli_env    A app : upli_orignator_agent_0 (link A0), upli_completer_agent_0 (A1)
   tl_env      TL-A  : tl_rx_agent completer (A0),       tl_tx_agent originator (A1)
   tl_env_b    TL-B  : tl_rx_agent completer (B0),       tl_tx_agent originator (B1)
   upli_env_b  B app : upli_orignator_agent_0 (B0),      upli_completer_agent_0 (B1)
   a2b_req_fifo, b2a_rsp_fifo, b2a_req_fifo, a2b_rsp_fifo   (TL-A <-> TL-B TLM pass-through)
```

A → B request and response:
```
A app orig --A0--> TL-A comp --a2b_req_fifo--> TL-B orig --B1--> B app comp (auto_response)
A app orig <--A0-- TL-A comp <--b2a_rsp_fifo-- TL-B orig <--B1-- B app comp
```

- Completer `collect_requests()` assembles Request + all OrigData beats → `comp_driver.req_out_ap`.
- Originator `collect_wr_responses()` / `collect_rd_responses()` → `orig_driver.rsp_out_ap`.
- `ualink_p2p_fwd_req_seq` / `ualink_p2p_fwd_rsp_seq` run forever in `m_env.run_phase` on the
  peer TL's sequencers. **Do not start test sequences on TL sequencers.**
- The TLM pass-through stands in for TL TX flits → link → TL RX until a TL RX transactor exists.

Agent pattern: thin UVM shells; logic is in plain classes — `*_common` (credit/handshake sampling,
counters), `*_active_common` (driving), `*_monitor_common` (monitor sampling). Driver
`run_phase` calls `common.start()` after each reset. Clocking-block macros: `` `ORIG_DRV_CB ``,
`` `ORIG_MON_CB ``, `` `COMP_DRV_CB ``, `` `COMP_MON_CB ``.

### Configs (four objects, created in `ualink_upli_base_test`)

| Config | Used by |
|---|---|
| `m_cfg` | `upli_env` (A app) |
| `m_tl_cfg` | `tl_env` (TL-A: `tl_tx_agent`=`orig_cfg[0]`, `tl_rx_agent`=`comp_cfg[0]`) |
| `m_cfg_b` | `upli_env_b` (B app) |
| `m_tl_cfg_b` | `tl_env_b` (TL-B) |

Key fields: `max_number_of_pool_request_cmd_credit[port]`, `max_number_of_pool_orig_data_credit[port]`
(completer releases), `max_number_of_pool_wr_rsp_credit[port]`, `max_number_of_pool_rd_rsp_credit[port]`
(originator releases), `auto_response` (completer answers every request).

## 4. Protocol behaviour implemented

1. Reset low 100 ns, de-asserted on a `posedge upli_clk` (spec 4.1).
2. Connection handshake (spec 4.3): `OrigClkReq`→`CompClkAck`, `CompClkReq`→`OrigClkAck`, one cycle
   after reset; both sides connect independently; nothing moves until all four are high; held until reset.
3. Initial credits on **port 0** (Pool, then VC, see 11), up to 4 per cycle (`*Num` = value+1), then
   `*CreditInitDone[0]` held high. Completer: Req + OrigData. Originator: WrRsp + RdRsp.
   Senders wait (`[credit-init]`, spec 2.6 p45): per port/channel, `*CreditInitDone` high for
   `cfg.credit_init_done_cycles` (2) clocks in a row (`update_credit_init()`), then ignored until reset.
   Read needs Req; Write/Atomic Req + OrigData. `cfg.wait_credit_init_done = 0` = negative tests only.
4. Originator sends a request only with credits: Read = 1 Req credit; Write/Atomic = 1 Req +
   `ReqNumBeats+1` OrigData credits (`check_credit_to_send_req()`).
5. OrigData: beat 0 in the same cycle as `ReqVld`, then back to back, `OrigDataOffset` 0..3,
   `OrigDataLast` on the final beat (`drive_orig_data_beats()`).
6. Responses: completer drives WrRsp (1 beat, 1 credit) and RdRsp (all beats, one credit per beat,
   `RdRspOffset`, `RdRspLast`). `auto_response`: Read/AtomicR (0x03/0x30) → RdRsp with
   one beat per 64-byte block touched (1..4); everything else → WrRsp; status OKAY; tag echoed; src/dst IDs swapped.
7. Credit return (`[credit-ret]`): after the initial credits, a completer gives back 1 Req credit per
   Request and 1 OrigData credit per beat received; an originator gives back 1 WrRsp credit per WrRsp
   and 1 RdRsp credit per beat. Same port, same Pool bit and VC as the beat (also Pool credits, `credit_ret_entry()`), up to 4 per port per cycle, as soon
   as the beat is seen (`track_consumed_credits()` queues, `drive_*_credits()` returns via
   `next_credit_return()` in `ualink_upli_common`). `cfg.credit_return = 0` turns it off.
8. Memory model (`[mem-model]`): `src/ualink_upli_mem_model.sv`, `bit [7:0] mem[bit [63:0]]`, one per
   completer config (`cfg.mem`, so one per accelerator). With `auto_response`, Write/WriteFull bytes
   with ByteEn=1 go to `(ReqAddr & ~63) + 64*beat + byte`; Read/AtomicR data comes from the same
   addresses (replaced the old `DA7A` pattern). Never-written bytes return `mem.fill_byte` (0xA5) or
   random (`mem.fill_random`), and the RdRsp log entry gets a `-- MEM:` info line (logger `mem` handle,
   set for links B1/A1 by the basic env). Scoreboards peek via `m_cfg_b.comp_cfg[0].mem.read_byte()`.
9. Scoreboard (`[upli-sb]`): `ualink_upli_env/ualink_upli_scoreboard.sv`, always on, one per direction in
   the basic env: `sb_a2b` (req side = A0 orig monitor, target = B1 **completer** monitor, `tgt_cfg` = B's
   comp_cfg[0]) and `sb_b2a` (B0 -> A1). Per link: one response per request with matching tag, response
   type, RdRsp/OrigData beat count/offset/last, status, Src/Dst swapped. Forwarding: B1 request == A0
   request. Reference memory updated with A's write data when the Write reaches B1; Read expectation
   snapshotted when the Read reaches B1; RdRsp compared on B1 and again on A0. End: outstanding (error
   only if target `auto_response`), ref_mem == `cfg.mem`. Errors `uvm_error` ID `UPLI_SB`. Duplicate
   outstanding tag = warning (`dup_tag_is_error`), because older seqs use random tags. Completer
   `monitor_common` now publishes WrRsp, RdRsp (per beat), Req/OrigData credits on `comp_mon_ap`.

10. Parity (`[parity]`): all 20 signals driven with the beat by `*_active_common` (`drive_*_credit_bus()`
   for credits, all 4 ports driven) and checked by the receiving agent in `*_common::rx_parity_errs()` /
   `check_parity()`; field lists are those of the spec 2.7 tables (no `*Pool`, ReqASI, AuthTag). Error =
   `uvm_error` ID `UPLI_PARITY` (monitor copy only). Data Error: beat poisoned per beat
   (`orig_data_beat_err` / `rd_rsp_data_beat_err`, copied by the p2p fwd seqs). Control Error: Drop Mode
   per agent until reset (`drop_mode`, `rx_drop()`). cfg: `parity_check`, `parity_drop_mode`,
   `parity_err_inj[UPLI_PAR_*] = n` (sender inverts the n-th one, once). No Isolation Mode.

11. Spec rules (`[spec-fix]`): `ualink_upli_transaction` answers what a Request means on the other
   channels: `has_orig_data()` (= `ReqCmd[5]`, so Write Message too), `expects_rd_rsp()` (Write Message
   by `ReqMetaData`: 0x02 = RdRsp, else WrRsp), `rd_rsp_beats()` (64-byte blocks touched; AtomicR and
   Write Message 1). Use these, do not list commands again. The scoreboard works out the Read beats on
   its own and reports `256-BYTE BOUNDARY`. Credits: `max_number_of_vc_*_credit[0][vc]` are released
   after the Pool credits; `take_rsp_credits()` in the completer uses the kind of the response's Pool
   bit first, then the other kind, per beat. Requests stay strict: `req_pool` picks the kind.
   `cfg.auth_active = 0` drives all AuthTags as 0.

Commands: Read 0x03, Write 0x28, WriteFull 0x29, WriteMessage 0x2A, AtomicR 0x30, AtomicNR 0x32.
`ReqLen` = DWs−1; `ReqNumBeats` = beats−1; `ReqCmd[5]=1` means OrigData follows.

## 5. Build, run, waves

From the repo root (`make` must run in `sim/` — use `-C`):

```
make -C tests/tb_ualink_upli_back_to_back_sys/sim clean comp
make -C tests/tb_ualink_upli_back_to_back_sys/sim run UVM_TEST=<test> VERBOSITY=UVM_MEDIUM
make -C tests/tb_ualink_upli_back_to_back_sys/sim fsdb UVM_TEST=<test>   # -> sim/upli.fsdb (Verdi)
make -C tests/tb_ualink_upli_back_to_back_sys/sim vpd  UVM_TEST=<test>   # -> sim/upli.vpd  (DVE)
```
Variables: `UVM_TEST`, `VERBOSITY`, `TIMEOUT` (ns), `ITERATIONS`, `SIM_ARGS` (extra plusargs). Recompile after any `.sv` change.
Open waves from `sim/`: `verdi -ssf upli.fsdb -dbdir simv.daidir &` or `dve -vpd upli.vpd &`.
Signals: `ualink_upli_top.upli_if.upli_orignator_interface[0]` (A, link A0), `upli_if_b...[1]` (B1).

## 6. Tests

| Test | What it proves |
|---|---|
| `ualink_upli_base_test` | builds both stacks, prints topology (base class) |
| `upli_hndshk_test` | handshake on links A0/A1; one Read reaches TL-A — passes |
| `upli_wr_test` | one 2-beat Write with OrigData reaches TL-A |
| `upli_rd_wr_test` | one Read + one Write reach TL-A and are forwarded to TL-B — passes |
| `upli_p2p_test` | A's Read+Write reach B's app; RdRsp (1 beat) + WrRsp return to A with matching tags |
| `upli_credit_return_test` | 16 Reads + 16 Writes A→B→A on 2 Req / 2 OrigData / 1 WrRsp / 1 RdRsp credits per link (`+NUM_PAIRS=<n>`) |
| `upli_credit_stall_test` | [credit-stall] TL-A completer keeps its credits (`cfg.hold_req_credits` / `cfg.hold_orig_data_credits`): requests on A0 wait first for Request, then for OrigData credits, and go on when they come back (`+STALL_CLKS=<n>`, `+NO_STALL=1` must FAIL) |
| `upli_sb_rand_test` | random overlapping Writes/Reads (partial BE, 1..4 beats, many outstanding, unique tags) checked by the scoreboard (`+NUM_TXNS=<n>`, default 64). `+SB_CORRUPT=1` pokes B's memory: run must FAIL with `UPLI_SB` errors (scoreboard self-test). Seq: `upli_sb_rand_seq` |
| `upli_credit_init_test` | `upli_sb_rand_test` traffic with random VCs; `upli_credit_init_checker` on links A0/B1 (signals only): no beat before `*CreditInitDone` was high 2 clocks, Pool credits returned with the beat's VC. `+NO_INIT_WAIT=1` must FAIL with `UPLI_CREDIT_INIT` errors (self-test) |
| `upli_parity_test` | clean traffic, then each of the 20 parity signals inverted once: exactly one `UPLI_PARITY` error, right signal and receiver; data errors poison only beat 1. `upli_parity_catcher` turns provoked errors into UVM_INFO, so pass = 0 errors |
| `upli_parity_drop_test` | one control parity error on A0 -> receiver in Drop Mode, nothing passes after it (`+PARITY_SIG=<n>`, default 2) |
| `upli_spec_rules_test` | directed: Read beat counts worked out by hand, atomics, a Write Message of every type, AuthTags 0 (`upli_link_rules_checker` on A0/B1). Seq: `upli_one_req_seq` (any field chosen) |
| `upli_vc_credit_test` | random traffic on Pool and VC credits, B1 responses on VC credits only, half of the Reads DW aligned; `upli_credit_init_checker` rule 4: every beat has a credit of the kind it names |
| `upli_b2a_test` | [b2a] only B sends random traffic (B0 -> A1), A answers from its memory; `sb_b2a`, `upli_credit_init_checker` on B0/A1, nothing A->B (`+NUM_TXNS`, `+SB_CORRUPT=1` must FAIL) |
| `upli_bidir_test` | [b2a] extends it: A and B send at the same time, same tags and addresses both ways; both scoreboards, checkers on all 4 links, directions must overlap |
| `upli_mem_wr_rd_test` | write then read back through B's memory, every byte checked; partial-BE overwrites; unwritten block reads fill; peeks B's memory (`+NUM_PAIRS=<n>`, default 8). Seqs: `upli_mem_wr_seq` / `upli_mem_rd_seq` (chosen addr) |

New test = sequence (`uvm_sequence #(ualink_upli_orignator_transaction)`, `randomize() with {...}`),
test extending `ualink_upli_base_test` (set credits in `build_phase`, start on
`m_env.upli_env.upli_orignator_agent[0].orig_sequencer`, keep the objection after the sequence
because `finish_item` returns when queued), and `` `include `` lines in the env package **after all
sequences it uses** (before `endpackage`). Without credits nothing is ever sent.

## 7. History: bugs found and fixed

- HDL wrapper: all 52 credit `assign`s were reversed (credit nets X). Credits flow receiver → sender.
- `ualink_upli_transaction::do_copy` copied no OrigData beats (`foreach` over the empty clone).
- Completer handshake and credit release were stubs; originator data driven from a separate thread
  (could miss the `ReqVld` cycle); a write whose data slot was busy was dropped.
- Reset de-asserted between clock edges; now on `posedge upli_clk`.
- TL agents shared config objects with the app agents; now separate (`m_tl_cfg`, `m_tl_cfg_b`).

## 8. Open issues and next steps

Next (in order): transaction field constraints (unique tags!) → coverage →
debug `ualink_tl_tx_flit_transactor` → write TL RX transactor → replace the TLM pass-through with flits.

Known limitations:
- Credits return immediately on receipt (no back-pressure / delayed-return model).
- Port 0 / X4_1 only: config credit arrays and `upli_req_q` were sized by width, not port count.
- `ualink_upli_env` hard-codes interface indices (all originator agents → if 0, completers → if 1).
- Memory model: atomics do not change memory; beat b always maps to `(ReqAddr & ~63) + 64*b` (per-beat
  `OrigDataOffset` is not used).
- Scoreboard: compares all 64 bytes of a RdRsp beat, also those outside ReqAddr/ReqLen, which the spec
  leaves undefined; no ordering rules checked (responses may come in any order); atomics not modelled.
- TL TX transactor: uncompressed **response** FTYPE set to 0x1 (must be 0x2); `data_64B` never
  allocated; POOL copied from UPLI ReqPool (must come from TL credit management); RD/WR derived
  from `req_cmd`; no read-response data half-flits, byte-enable / atomic half-flits, packing,
  flow control or 4-request / 8-response rate limits.
- `make regress` lists a non-existent test and builds wrong log names.

## 9. How to work on this project

- **Deliver changes as bash scripts** the user runs from the repo root: idempotent (marker check,
  `[skip]` on re-run), backup each changed file once as `<file>.<tag>.bak` (git ignores `*.bak`),
  **preserve CRLF** line endings (most files are CRLF: convert to LF, edit, convert back),
  fail loudly with the restore command if an anchor is not found.
- **Apply the same change to the `moba_12/18` mirror** in the same turn and push, so the reference
  stays current.
- Compile-check before handing over when possible (e.g. slang/pyslang against UVM sources); the
  modport-to-class-member assignments in `*_common::set_interface` are accepted by VCS.
- Transaction log (always on): every run writes `sim/upli_from_acc00A_s0.log` (links A0, B1) and `sim/upli_from_acc00B_s0.log`
  (B0, A1), named after the requesting accelerator's ID and the station, one per station; `ualink_upli_txn_logger` on each link's originator `orig_mon_ap`, built by the basic env.
  PCIe-VIP style: one entry per transaction (Request + write data, WrRsp, RdRsp + beats), wide columns
  (Time ns = Request / first beat, single column since UPLI is parallel; Dir, Type, Tag, Cmd/Status, Address, Bytes, Beats, P, VC, CrdLeft, Lat), data as
  4-dword rows, `**` problem lines, HOW TO READ at top, summary per link at the end. README §4 documents it.
  `*_common` runs in driver and monitor copies: only the copy with `mon_ap_en = 1` (monitor) writes the AP.
- DL Flit log (always on): `sim/dl_from_acc<ID>_s<station>p<port>.log`, one entry per DL Flit in order of sending.
  `ualink_dl_flit_logger` (Data_Link_Layer/ualink_dl_env) only listens; it pairs sent, arrived and accepted flits by
  `ualink_dl_flit.id`, so code that changes a flit on the way must keep the id. Layout like a PCIe log, everything printed.
- Debugging a stuck transaction: logs print one line per hop (`UPLI_COMP_RX`, `TL_P2P`,
  `UPLI_COMP_TX`, `UPLI_ORIG_RX`, `UPLI_P2P`); the last line shows where it stopped. Check credits
  (`*_credit_init_done`, `*_credit_vld`) first.
- "Test not found" at run time = the test is not `` `include ``d in the env package, or `simv` is stale.
- Commit only sources: `README.md src ualink_upli_* tests/.../{env,hdl,pkg,test,top} sim/Makefile`;
  never `simv`, logs, `DVEfiles/`, `novas.*`, `dump_vpd.tcl`, `*.bak`.
