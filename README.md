# UALink UPLI VIP

A UVM verification IP for the **UALink Protocol Level Interface (UPLI)**, the interface between an
accelerator (or switch) and the UALink Transaction Layer (TL). It follows the
UALink 200 Rev 1.0 specification (Chapter 2 UPLI, Chapter 4 reset/connection, Chapter 5 TL).

It provides:

- a **UPLI Originator agent** — drives the Request and OrigData channels, receives responses
- a **UPLI Completer agent** — receives Requests/OrigData, returns credits, drives responses
- a **TL environment** — the TL's two UPLI ports plus a TX flit transactor (work in progress)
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
│   └── ualink_tl_transaction.sv           TL flit / half-flit item
├── ualink_upli_orignator_agent/           agent, driver, monitor, sequencer, *_common classes
├── ualink_upli_completer_agent/           agent, driver, monitor, sequencer, *_common classes
├── ualink_upli_env/ualink_upli_env.sv     creates N originator + N completer agents
├── Transaction_Layer/
│   ├── ualink_tl_env/                     TL env: tl_rx_agent, tl_tx_agent, tx_transactor
│   └── ualink_tl_tx_flit_transactor/      UPLI transaction -> 64-byte TL flits
└── tests/tb_ualink_upli_back_to_back_sys/
    ├── top/ualink_upli_top.sv             clock, reset, interface, run_test()
    ├── hdl/ualink_upli_hdl_wrapper.sv     wires originator[i] <-> completer[i]
    ├── pkg/ualink_upli_env_pkg.sv         test package: includes env, sequences, tests
    ├── env/                               ualink_upli_basic_env, ualink_upli_cust_config
    ├── test/                              tests and sequences
    └── sim/Makefile                       compile / run / waves
```

The Makefile compiles only `top/ualink_upli_top.sv`; every other file is found through the
`+incdir+` paths and `` `include `` lines. **A new file in an existing folder needs no Makefile change.**

---

## 3. Testbench architecture

The testbench models **two accelerators, A and B**, each with its own UPLI interface,
application-side UPLI agents and TL-side UPLI agents. TL-A and TL-B are joined by a
TLM pass-through that stands in for TL TX flits → link → TL RX until the TL RX transactor exists.

```
 ualink_upli_top
 ├── upli_if   + u_upli_hdl_wrapper     Accelerator A  (config_db "upli_vif")
 └── upli_if_b + u_upli_hdl_wrapper_b   Accelerator B  (config_db "upli_vif_b")
     each: upli_orignator_interface[0..1] <-> upli_completer_interface[0..1]

 uvm_test_top
 └── m_env (ualink_upli_basic_env)
     ├── upli_env    A application: upli_orignator_agent_0 (A0), upli_completer_agent_0 (A1)
     ├── tl_env      TL-A:          tl_rx_agent (completer, A0), tl_tx_agent (originator, A1)
     ├── tl_env_b    TL-B:          tl_rx_agent (completer, B0), tl_tx_agent (originator, B1)
     ├── upli_env_b  B application: upli_orignator_agent_0 (B0), upli_completer_agent_0 (B1)
     └── a2b_req_fifo, b2a_rsp_fifo, b2a_req_fifo, a2b_rsp_fifo  (TL-A <-> TL-B)
```

| Link | Originator side | Completer side | Carries |
|---|---|---|---|
| A0 | `upli_env.upli_orignator_agent_0` (A app) | `tl_env.tl_rx_agent` (TL-A) | A's requests into TL-A; responses back to A |
| A1 | `tl_env.tl_tx_agent` (TL-A) | `upli_env.upli_completer_agent_0` (A app) | B's requests out of TL-A to A |
| B0 | `upli_env_b.upli_orignator_agent_0` (B app) | `tl_env_b.tl_rx_agent` (TL-B) | B's requests into TL-B |
| B1 | `tl_env_b.tl_tx_agent` (TL-B) | `upli_env_b.upli_completer_agent_0` (B app) | A's requests out of TL-B to B; B's responses back |

**A → B read/write and its response:**

```
A app originator --A0--> TL-A completer --a2b_req_fifo--> TL-B originator --B1--> B app completer
A app originator <--A0-- TL-A completer <--b2a_rsp_fifo-- TL-B originator <--B1-- (auto_response)
```

- A TL completer collects each Request with all its OrigData beats and writes it to
  `comp_driver.req_out_ap`.
- A TL originator collects each WrRsp and each complete RdRsp burst and writes it to
  `orig_driver.rsp_out_ap`.
- `ualink_p2p_fwd_req_seq` / `ualink_p2p_fwd_rsp_seq` (in `env/ualink_p2p_fwd_seqs.sv`) run in
  `m_env.run_phase` and replay those items on the peer TL's sequencer.
- A completer with `auto_response = 1` answers every request: Read/AtomicR → RdRsp with data,
  everything else → WrRsp; status OKAY, tag echoed.

Interfaces are assigned in `ualink_upli_env.sv` and `ualink_tl_env.sv` with
`upli_vif.get_orignator_if(n)` / `get_completer_if(n)`.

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
3. **Initial credits** (spec 2.6) — the completer releases Request and OrigData credits on port 0
   (up to 4 per cycle, `*Num` = value+1) and then asserts `*CreditInitDone[0]`.
4. **Request** — the originator sends only when it holds a credit: a Read needs 1 Request credit,
   a Write/Atomic needs 1 Request credit + `ReqNumBeats+1` OrigData credits.
5. **OrigData** — beat 0 in the same cycle as `ReqVld`, remaining beats back to back,
   `OrigDataOffset` 0,1,2,3 and `OrigDataLast` on the final beat.
6. **Response credits** — each originator releases WrRsp and RdRsp credits on port 0 and asserts
   `WrRspCreditInitDone[0]` / `RdRspCreditInitDone[0]`.
7. **Responses** — a completer drives WrRsp (1 beat, 1 credit) and RdRsp (all beats back to back,
   `RdRspOffset`, `RdRspLast`, one credit per beat).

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
| `make regress` | runs every test in `REGRESS_TESTS` (see Known limitations) |
| `make help` | lists targets and variables |

| Variable | Default | Meaning |
|---|---|---|
| `UVM_TEST` | `ualink_upli_base_test` | test class to run |
| `VERBOSITY` | `UVM_LOW` | `UVM_LOW` / `UVM_MEDIUM` / `UVM_HIGH` |
| `TIMEOUT` | `20000` | `+UVM_TIMEOUT`, in ns |
| `ITERATIONS` | `1` | number of runs, each with a random seed |
| `TRACE` | unset | `1`: transaction log (`+UPLI_TRACE`); `2`: also data / byte enables (`+UPLI_TRACE_VERBOSE`) |
| `SIM_ARGS` | unset | extra plusargs for `simv`, e.g. `SIM_ARGS=+NUM_PAIRS=4` |

Examples:

```bash
make -C tests/tb_ualink_upli_back_to_back_sys/sim clean comp
make -C tests/tb_ualink_upli_back_to_back_sys/sim run UVM_TEST=upli_wr_test VERBOSITY=UVM_MEDIUM
make -C tests/tb_ualink_upli_back_to_back_sys/sim run UVM_TEST=upli_wr_test ITERATIONS=5
```

Recompile (`clean comp`) after changing any `.sv` file. Waveform defines are compile-time, so
`fsdb` / `vpd` / `vcd` always recompile.

### Transaction log <!-- [upli-trace] [upli-trace-doc] -->

A text log of every UPLI beat and credit update, so you can follow traffic without waveforms.

#### Turning it on

```bash
make -C tests/tb_ualink_upli_back_to_back_sys/sim run UVM_TEST=upli_credit_return_test TRACE=1
make -C tests/tb_ualink_upli_back_to_back_sys/sim run UVM_TEST=upli_credit_return_test TRACE=2   # + data
```

`TRACE=1` passes `+UPLI_TRACE` to `simv`; `TRACE=2` passes `+UPLI_TRACE_VERBOSE`, which also prints
the data (and byte enables for write data) of every beat. Running `simv` by hand, add the plusarg
yourself. No recompile is needed to switch it on or off. Without the plusarg no logger is built.

#### Where it is written

Two files in the `sim/` folder (overwritten by each run; `make clean` deletes them):

| File | Links in it | What you see |
|---|---|---|
| `upli_A2B.log` | A0 (A app originator → TL-A completer), B1 (TL-B originator → B app completer) | requests made by accelerator **A**, and B's responses to them |
| `upli_B2A.log` | B0 (B app originator → TL-B completer), A1 (TL-A originator → A app completer) | requests made by accelerator **B**, and A's responses to them |

A request is logged once per link it crosses, with the same tag. A's Read appears first on **A0**,
then on **B1**; B's RdRsp appears first on **B1**, then on **A0**. Lines are in time order.
Each file starts with a HOW TO READ block and the list of links in it.

#### Columns

Example (times in the default `$timeformat`, i.e. ps with `-timescale=1ns/1ps`):

```
#         TIME  LINK CHAN        P VC    TAG  CMD/STATUS     ADDR             SIZE BEAT   INFO
       1250000  A0   REQ         0 pool  01a  READ           000000000001000    64 -      crd=1 src=0 dst=1
       1250000  A0   CRD:REQ     0 pool                                                   +1 crd=2
       1310000  A0   RDRSP       0 pool  01a  OKAY                                 0/1    crd=0 last lat=60000 req@1250000 (READ)
```

| Column | Meaning |
|---|---|
| `TIME` | simulation time of the clock edge the beat was sampled on (in `$timeformat` units) |
| `LINK` | link the beat was seen on: `A0`, `A1`, `B0`, `B1` (see the table above) |
| `CHAN` | UPLI channel of the line (see below) |
| `P` | UPLI port number (`ReqPortID`, `OrigDataPortID`, ... or the credit port). Always `0` today: the VIP runs X4_1 (one port) only |
| `VC` | which credit the beat uses: `pool` = shared pool credit (`*Pool`=1), `vc<n>` = credit of virtual channel *n*. Always `pool` today, because the initial credits are pool credits |
| `TAG` | request tag in hex (`ReqTag`, `WrRspTag`, `RdRspTag`). ODATA lines show the tag of the Write the beat belongs to |
| `CMD/STATUS` | REQ: command (`READ`, `WRITE`, `WRITE_FULL`, `WRITE_MESSAGE`, `ATOMIC_RETURN`, `ATOMIC_NO_RETURN`, else `CMD_0x..`). WRRSP / RDRSP: status (`OKAY`, else `STATUS_0x..`) |
| `ADDR` | request address, hex (REQ only) |
| `SIZE` | request size in bytes = (`ReqLen`+1) × 4 (REQ only) |
| `BEAT` | REQ: number of OrigData beats that follow (`-` for no data). ODATA / RDRSP: `offset/total`, e.g. `1/2` = second of two beats. WRRSP: `1` |
| `INFO` | everything else about the line (see below) |

**CHAN values**

| CHAN | Channel | Direction |
|---|---|---|
| `REQ` | Request | originator → completer |
| `ODATA` | Originator data (write data), one line per beat | originator → completer |
| `WRRSP` | Write response | completer → originator |
| `RDRSP` | Read response data, one line per beat | completer → originator |
| `CRD:REQ` | Request credits, given by the completer to the originator | completer → originator |
| `CRD:ODATA` | OrigData credits, given by the completer to the originator | completer → originator |
| `CRD:WRRSP` | WrRsp credits, given by the originator to the completer | originator → completer |
| `CRD:RDRSP` | RdRsp credits, given by the originator to the completer | originator → completer |

**INFO on traffic lines**

| Text | Meaning |
|---|---|
| `crd=n` | credits the **sender** of this beat has left for this channel / port / VC after the beat used one. Every REQ, ODATA beat, WRRSP and RDRSP beat uses one credit |
| `last` | `*Last` is set: last beat of the burst |
| `src=x dst=y` | (REQ) source and destination physical accelerator IDs |
| `asi=x` | (REQ) address space identifier, shown when not 0 |
| `lat=t` | (WRRSP, last RDRSP beat) response latency: time from the request to this response on this link |
| `req@t (CMD)` | when the matching request was seen on this link, and its command |

**INFO on credit lines (`CRD:...`)**

`+1 crd=2` means: this cycle the receiver gave **1** credit back for that channel (port `P`, `VC`),
and the sender now holds **2** unused credits. The first credit lines of a link are the initial
credits sent after the handshake; later ones are credit returns (one per beat received).
`crd=` goes down by one on every beat and up on every credit line, so a channel whose `crd=` stays
at 0 has stopped getting credits back and is stalled.

#### Flags

Anything starting with `!` in INFO is a problem. `grep '!' upli_*.log` lists them all.

| Flag | Meaning |
|---|---|
| `!NO_CREDIT` | beat sent while the sender had no credit left (`crd=` negative) |
| `!DUP_TAG` | request uses a tag that is still waiting for its response |
| `!NO_REQUEST` | response whose tag matches no outstanding request on this link |
| `!WRRSP_FOR_READ` / `!RDRSP_FOR_WRITE` | response type does not fit the request (Read / AtomicR get RdRsp, everything else WrRsp) |
| `!BEATS n of m` | read response ended after *n* beats, `RdRspNumBeats` said *m* |
| `!LAST_EARLY` | write data `Last` came before all beats of `ReqNumBeats` |
| `!NO_LAST` | all write beats arrived but the last had no `Last` |
| `!DATA_ERROR` | `OrigDataError` / `RdRspDataError` set |

#### Summary

When the test ends, each link adds a summary (example):

```
# ==== Summary: link A0 (A app orig  -> TL-A comp) ====
#   Requests     : READ=16 WRITE=16
#   OrigData     : 32 beats
#   WrRsp        : 16
#   RdRsp        : 16 (16 beats)
#   Credit updates: 70
#   Read  latency: min ...  avg ...  max ...  (16)
#   Write latency: min ...  avg ...  max ...  (16)
#   Outstanding  : none
#   Credits left : [ODATA p0 pool]=2 [RDRSP p0 pool]=1 [REQ p0 pool]=2 [WRRSP p0 pool]=1
```

`Outstanding` lists requests that never got a response (tag, command, time sent): in a hang, start
there. `Credits left` is each sender's final balance; after a clean test it equals the initial
credits. If anything was wrong, the main sim log also gets a `UPLI_TRACE` line for that link.

#### Useful commands

```bash
grep ' A0 ' upli_A2B.log                # one link
grep -v CRD: upli_A2B.log               # traffic only, no credit lines
grep ' 01a ' upli_*.log                 # follow tag 0x01a through every hop
grep '!' upli_*.log                     # every flagged problem
grep -A12 'Summary' upli_*.log          # the summaries
```

#### How it is built

`ualink_upli_env/ualink_upli_txn_logger.sv` is a passive `uvm_subscriber`. `ualink_upli_basic_env`
creates four of them (`trace_a0`, `trace_a1`, `trace_b0`, `trace_b1`) when `+UPLI_TRACE` is given and
connects each to its link's originator monitor (`orig_monitor.orig_mon_ap`), which samples all
eight channels of the link. No driver or monitor behaviour changes.

### Viewing waveforms

```bash
cd tests/tb_ualink_upli_back_to_back_sys/sim
verdi -ssf upli.fsdb -dbdir simv.daidir &     # after make fsdb
dve -vpd upli.vpd &                           # after make vpd
```

Useful signals: `ualink_upli_top.upli_if.upli_orignator_interface[0]` —
`orig_clk_req`, `comp_clk_ack`, `comp_clk_req`, `orig_clk_ack`, `req_credit_vld`,
`req_credit_init_done`, `req_valid`, `req_cmd`, `req_tag`, `orig_data_vld`, `orig_data_offset`,
`orig_data_last`. The same names under `upli_completer_interface[0]` show the TL side.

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
            req_port_id   == 0;               // only port 0 has credits today
            req_vc        == 0;
            req_pool      == 1;               // pool credits are released
            req_addr[1:0] == 2'b00;           // DW aligned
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
keep the address inside one 256-byte block, and give `orig_data` and `orig_data_byte_en`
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
    // Credits TL-A's completer (link A0) releases on port 0.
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

The base test creates four config objects. Each is a `ualink_upli_cust_config` with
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
| `bifurgation_mode` | `UPLI_BIF_X4_1` (1 port, default), `X2_2`, `X1_4` |
| `max_number_of_vc_*_credit[port][vc]` | per-VC credits (not used yet) |
| `*_width` | active signal widths (masked when driving) |

Defines in `ualink_upli_defines.sv`: `UPLI_MAX_*_WIDTH` (signal widths),
`UPLI_NUM_OF_ORIGINATOR` / `UPLI_NUM_OF_COMPLETER` (agents per `upli_env`, default 1),
`UPLI_NUM_OF_ORIGNATOR_IF` (link pairs per interface, 2).

## 8. Status and known limitations

| Feature | Status |
|---|---|
| Connection handshake (both directions) | Done |
| Request + OrigData initial credits, `*CreditInitDone` (port 0, pool) | Done |
| Read request, Write request with OrigData beats | Done (`upli_hndshk_test`, `upli_wr_test`, `upli_rd_wr_test`) |
| Two accelerators (A, B) joined TL-to-TL | Done — TLM pass-through, not flits yet |
| WrRsp / RdRsp credits, response driving, auto response | Done (`upli_p2p_test`) |
| Credit return after a beat is received | Done (`upli_credit_return_test`) — same port, same Pool/VC, up to 4 per port per cycle; `cfg.credit_return = 0` turns it off |
| Transaction log (`TRACE=1`) | Done — `upli_A2B.log` / `upli_B2A.log`, request/response pairing, credits, summary |
| TL TX flits → TL RX decode between A and B | Not yet — TL RX transactor missing |
| Parity generation and checking | Not yet |
| Multi-port (X2_2 / X1_4) | Not yet — config arrays are sized by width, not port count |

Other known issues:

- Credits are returned as soon as a beat is received (no back-pressure model yet). <!-- [credit-ret] -->
- `ualink_upli_env` connects every originator agent to interface 0 and every completer agent to
  interface 1, so more than one agent of each type is not supported yet.
- `make regress` lists a test that does not exist and builds wrong log names; use `make run`.

## 9. Reference

- UALink 200 Rev 1.0 Specification — Chapter 2 (UPLI), Chapter 4 (reset and connection),
  Chapter 5 (Transaction Layer)
- `doc/UALink_VIP_Architecture.pdf`
