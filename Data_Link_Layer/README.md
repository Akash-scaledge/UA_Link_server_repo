# UALink Data Link (DL) layer VIP, Release 1 and Release 2 (up to milestone M5)

One reusable UVM endpoint, `ualink_dl_env`. It packs 64-byte TL Flits into
640-byte DL Flits and unpacks them again (UALink 200 Rev 1.0, section 6.3).
It is TLM only: no pins and no clock.

`ualink_dl_config.llr_enable` selects the mode. 0 is the default: Release 1, unchanged.
1 is Release 2, see [Release 2 mode](#release-2-mode). Both ends of a link need the same value.

## Ports

| Port | Type | Connect to |
|---|---|---|
| `tl_tx_export` | `uvm_analysis_export #(ualink_tl_transaction)` | the TL's `flit_ap` |
| `tl_rx_ap` | `uvm_analysis_port #(ualink_dl_tl_flit)` | the receiver of rebuilt TL Flits |
| `dl_tx_ap` | `uvm_analysis_port #(ualink_dl_flit)` | the PL, transmit side |
| `dl_rx_export` | `uvm_analysis_export #(ualink_dl_flit)` | the PL, receive side |

Create one environment per endpoint. Two endpoints without a PL:

```systemverilog
dl_a.dl_tx_ap.connect(dl_b.dl_rx_export);
dl_b.dl_tx_ap.connect(dl_a.dl_rx_export);
```

Loopback of one endpoint: `dl_a.dl_tx_ap.connect(dl_a.dl_rx_export);`

Settings are in `ualink_dl_config`; set it in `uvm_config_db` as `"cfg"`.
Do not change an object after it was written to a port. Clone it instead.

## Compile and run

```
cd tests/tb_ualink_dl_back_to_back_sys/sim
make regress                              # compile and run all twelve tests
make run UVM_TEST=ualink_dl_carry_test    # one test, after make comp
make regress COV=1                        # also collect line coverage
make regress_r2                           # compile and run the Release 2 tests
make cov                                  # write the coverage report to cov_report
```

`COV=1` compiles with `-cm line -cm_line svtb`, because VCS covers the lines of class
code only with that option. `make cov` includes all runs since the last `make clean`.

Compile order: `ualink_upli_pkg.sv`, `ualink_tl_pkg.sv`, `ualink_dl_pkg.sv`,
`ualink_dl_tb_pkg.sv`, `ualink_dl_top.sv`. The Makefile has the include paths.

Every test ends with `TEST PASSED: <name>` or `TEST FAILED: <name>`.

| Test | What it sends | Expected |
|---|---|---|
| `ualink_dl_single_flit_test` | 1 TL Flit | 1 DL Flit, CRC `cf a0 05 09` |
| `ualink_dl_two_flit_test` | 2 TL Flits | 1 DL Flit, CRC `c9 43 5c fc` |
| `ualink_dl_carry_test` | 10 TL Flits | 2 DL Flits, 3 sectors carried, CRC `e3 95 ed 70` and `0c 50 4a e1` |
| `ualink_dl_full_rate_test` | 157 TL Flits | exactly 16 DL Flits, last CRC `28 94 d3 36` |
| `ualink_dl_msg_bits_test` | 1 TL Flit with M0 = 1 | SH0 `14`, CRC `f5 3e 9a 97` |
| `ualink_dl_random_test` | random data and gaps, both directions | all TL Flits arrive, sequence number wraps |
| `ualink_dl_crc_error_test` | 40 TL Flits, DL Flit 2 corrupted | one CRC error, 9 TL Flits delivered, works after `reinit()` |
| `ualink_dl_adapter_error_test` | 3 good and 2 malformed TL items | 2 errors, 3 TL Flits delivered |
| `ualink_dl_crc_random_test` | 16 CRC errors: TL data, segment header, flit header and CRC field, one or several bits, both directions | each one is reported once and stops the receiver, works after `reinit()` |
| `ualink_dl_seq_error_test` | 10 sequence errors: wrong numbers, 0, a lost and a repeated DL Flit, both directions | the same, with `DL_RX_SEQ` |
| `ualink_dl_hdr_error_test` | 36 illegal flit headers: every other op and every reserved bit, both directions | the same, with `DL_RX_HDR` |
| `ualink_dl_nop_test` | random traffic with NOP Flits in between, both directions | all TL Flits arrive, the NOP Flits are ignored |

The error tests print the errors they provoke as `UVM_INFO` with the text
`[expected error]`.

## Release 2 mode

Built so far: DL link states, NOP Flits, Explicit and Ack headers written when a flit is
sent, one thread per endpoint for all state changes (`ualink_dl_slot_engine`), the Tx and
Rx replay buffers, Acks, Replay Requests and retransmission, and the ack timeout.

A flit with a CRC error is dropped and reported as `UVM_INFO` only, because the replay
repairs it. Illegal headers are still errors.

| Addition to `ualink_dl_env` | Use |
|---|---|
| `rs_ind_export` | input for RS indications: no fault, local fault, remote fault, control flit received. May stay unconnected; then the DL assumes no fault |
| `link_status_ap` | every change of the link state with its reason |
| `tl_put_export` | `uvm_nonblocking_put_imp #(ualink_tl_transaction)`, an input for TL Flits that can refuse. Use it or `tl_tx_export`, not both |
| `enable()` | enable by the higher layer. Done once at start-up when `cfg.auto_enable` is 1, and needed again after every link down |
| `error_containment()` | takes the link down |
| `cfg.replay_depth` | entries of the Tx replay buffer, 1 to 255, default 64. For full rate it needs the round trip in flit times plus one |
| `cfg.rx_replay_limit` | dropped flits until the Replay Requests are sent again, 1 to 255, default 50. It should be twice the round trip |
| `cfg.ack_time_out` | flit times without an Ack until the link goes down. 0 is the default, 1 ms. Other values are for tests and are printed at the end |
| `slot_info` | tells the transmitter which codewords the RS uses itself. A default without such codewords is built in |

Each flit time has these steps: process what arrived earlier, count the ack timer, update the link state, choose
the source and the header, send, pack the next payload. A flit that arrives exactly on a
slot boundary is processed in the next slot, so the simulation order does not matter.

A payload is packed only after an entry of the Tx replay buffer was reserved. It gets its
sequence number at its first transmission and stays in the buffer until an Ack covers it.
While the buffer is full, NOP Flits are sent and further TL Flits wait in `tl_in_fifo`.

`tl_put_export.try_put(t)` returns 0 while the DL has no place for a TL Flit: outside DL Up,
during a replay, while the Tx replay buffer is full, and while four TL Flits wait in front of
the packer. The TL then keeps the flit and tries again, so it is stalled as 6.6.1 asks.
`tl_tx_export` cannot refuse: there the flits wait in `tl_in_fifo`.

At link down the DL drops every TL Flit that it accepted, resets all sequence numbers and
reports how many were not acknowledged. TL Flits that wait for the first DL Up are kept. Call
`enable()` again only when both ends are in DL Idle and no DL Flit is on the link.

| Test (`make regress_r2`) | What it checks |
|---|---|
| `ualink_dl_header_golden_test` | exact bytes of NOP and payload flits with Explicit and Ack header |
| `ualink_dl_explicit_interval_test` | every seventh flit is an Explicit Flit |
| `ualink_dl_nop_idle_test` | one NOP Flit per flit time when idle, with the right number and Ack |
| `ualink_dl_nop_mix_test` | random traffic with delay, blocked codewords and sequence wraparound |
| `ualink_dl_link_up_test` | DL Up needs the enable, ten NOP Flits sent and two consecutive flits received |
| `ualink_dl_link_down_test` | four control flits and error containment take the link down, three do not |
| `ualink_dl_link_fault_test` | local and remote faults in DL Idle, DL NOP and DL Up |
| `ualink_dl_link_restart_test` | 20 link downs at random times during traffic |
| `ualink_dl_ack_basic_test` | every payload flit is acknowledged, by NOP and payload flits |
| `ualink_dl_ack_multiple_test` | one Ack for the oldest flit, for some and for all |
| `ualink_dl_ack_duplicate_test` | repeated Acks change nothing |
| `ualink_dl_ack_invalid_test` | Acks that are too old, never sent or 0 remove nothing |
| `ualink_dl_seq_wrap_test` | more than two rounds of sequence numbers with Acks |
| `ualink_dl_seq_calc_test` | the 9-bit number is worked out from three bits, over the wrap |
| `ualink_dl_seq_invalid_test` | number 0 and reserved op codes are dropped and reported |
| `ualink_dl_reserve_commit_test` | life of an entry of the Tx replay buffer |
| `ualink_dl_buffer_full_test` | depths 1, 4, 64 and 255: exactly that many flits without an Ack |
| `ualink_dl_rx_buffer_test` | late consumption: order kept, nothing lost, Ack not delayed |
| `ualink_dl_replay_golden_test` | every header of both ends, flit by flit against the reference model: one CRC error, and an error in the first replayed flit |
| `ualink_dl_replay_one_test` | one CRC error at every position of a burst, three delays: one replay each |
| `ualink_dl_replay_many_test` | replays of 80 flits and more |
| `ualink_dl_replay_traffic_test` | single errors in both directions during random traffic |
| `ualink_dl_request_groups_test` | three Replay Requests in different codeword groups of 1, 2 and 4; a lost group |
| `ualink_dl_request_lost_test` | two of the three copies have a CRC error |
| `ualink_dl_request_invalid_test` | requests with wrong numbers or with nothing outstanding |
| `ualink_dl_request_window_test` | the window of 12 flits, and a restart of a running replay |
| `ualink_dl_ack_in_replay_test` | Acks during a replay, Ack and request in one flit time, new payload during a replay |
| `ualink_dl_replay_first_lost_test` | the first replayed flit is bad one to three times |
| `ualink_dl_crc_burst_test` | 1 to 20 CRC errors in a row |
| `ualink_dl_silent_loss_test` | 1 to 7 flits in a row vanish |
| `ualink_dl_ack_timeout_test` | link down after exactly the set time; what restarts the time and what does not |
| `ualink_dl_ack_timeout_default_test` | the default of 1 ms (the slowest test) |
| `ualink_dl_reset_in_replay_test` | link down, fault and `reinit()` during a recovery |
| `ualink_dl_random_errors_test` | up to 10% CRC errors in both directions with random traffic |
| `ualink_dl_tl_refuse_test` | `tl_put_export` takes nothing before DL Up, with a full buffer, during a replay and after link down |
| `ualink_dl_tl_refuse_traffic_test` | full rate through `tl_put_export`, then CRC errors: nothing is lost or taken without a place |
| `ualink_dl_tl_queue_test` | `tl_tx_export` during a long replay: 800 TL Flits wait and none is lost |

These tests use a codeword link model (`ualink_dl_tb_cw_link`): one DL Flit or one control
flit per flit time, with delay, FEC interleave groups, and errors in one codeword or a
whole group. `ualink_dl_tb_partner` replaces one transmitter by flits written by hand.
`ualink_dl_tb_ack_watch` checks every Ack on links without errors. `ualink_dl_llr_checker`
in each endpoint checks every flit that is sent, replays included, only from what crossed
the ports; it uses no register, function or header type of the DL. The link model creates RS indications only; it is no model of the PL.

## Verification status

- Release 2, M1 to M5 (Verilator 5.054, seeds 1 to 20, the 1 ms test with 4 seeds): 12
  Release 1 tests and 37 Release 2 tests pass.
- Faults put into scratch copies: 29 of 30 found for M1 and M2, 33 of 36 for M3 and M4,
  12 of 12 for the TL port and the checker.
  The other four change nothing that can be seen on the link: the range checks for Acks and
  requests (the check against the buffer is stricter), clearing Rx_bad_crc_count at the
  limit (the recovery clears it anyway), and packing one payload during a replay.
- The DL team reported on 29 December 2026 that all tests of M1 pass. M2 to M5 have not
  run on VCS yet.
- The UPLI, TL and DL together run in `tests/tb_ualink_upli_back_to_back_sys`, where
  `ualink_upli_basic_env` creates one DL endpoint below each TL with `llr_enable = 1`. All its
  tests pass on Verilator, also with CRC errors. Not run on VCS yet.
- The functional coverage of Release 2 was not reviewed yet. It needs a VCS report.
- Release 1: the first eight tests pass on VCS with seeds 1 to 20, as reported by the DL team on
  24 December 2026. The four receive tests at the end of the table and `COV=1` have
  not run on VCS yet.
- All twelve tests pass on Verilator 5.054 with UVM 2017-1.0 and seeds 1 to 20.
- The code elaborates in slang against UVM 1.1d with the TL of this branch.
- Expected values come from a separate Python model, not from UALink.
- When reading the VCS logs, look first at: `process::kill()` and restart in `ualink_dl_worker`, the
  covergroups, and the `uvm_analysis_imp_decl` classes.

## Limits of Release 2

- The rules for `Rx_replay_limit` are implemented as written (6.6.6.4). In the reference model
  they delivered wrong data in 31 of 300 runs with 12 flit times of delay and 20% CRC
  errors, in 2 of 300 with 5%, and never with delays of 1 and 4.
- Flits that vanish without a CRC error are found by three bits of the number. Eight in a
  row can stay unnoticed, and at the wrap from 511 to 1 already seven, because number 0
  is not used. This follows from 6.6.4.1.
- With `tl_tx_export` the TL is never stalled (6.6.1): its flits wait in `tl_in_fifo`.

## Limits of Release 1

- Payload flits only. NOP, Ack, Replay Request and the replay buffer belong to
  Release 2. The transmitter sends nothing when there is no TL Flit.
- After a CRC, header or sequence error the receiver reports it and delivers
  nothing until `ualink_dl_env.reinit()`. Call it for both ends together.
- The receiver ignores NOP Flits and does not check their sequence number.
- `ualink_tl_transaction` on this branch has no message indicators, so M1 and M0
  are sent as 0. For a TL that has the field `msg_ind`, compile with
  `make regress TL_MSG_IND=1`.
- `tl_in_fifo` is unbounded. It warns at 64 waiting flits and reports an error at
  1024, and it never drops one.

## Assumptions to confirm

1. FH0 holds flit header bits 7:0, FH2 bits 23:16.
2. M0 is the lower of the two message bits in the segment header.
3. The CRC covers the CRC field as zeros.
