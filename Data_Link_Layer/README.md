# UALink Data Link (DL) layer VIP, Release 1

One reusable UVM endpoint, `ualink_dl_env`. It packs 64-byte TL Flits into
640-byte DL Flits and unpacks them again (UALink 200 Rev 1.0, section 6.3).
It is TLM only: no pins and no clock.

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

## Verification status

- The first eight tests pass on VCS with seeds 1 to 20, as reported by the DL team on
  24 December 2026. The four receive tests at the end of the table and `COV=1` have
  not run on VCS yet.
- All twelve tests pass on Verilator 5.054 with UVM 2017-1.0 and seeds 1 to 20.
- The code elaborates in slang against UVM 1.1d with the TL of this branch.
- Expected values come from a separate Python model, not from UALink.
- When reading the VCS logs, look first at: `process::kill()` and restart in `ualink_dl_worker`, the
  covergroups, and the `uvm_analysis_imp_decl` classes.

## Limits of Release 1

- Payload flits only. NOP, Ack, Replay Request and the replay buffer are planned
  for Release 2. The transmitter sends nothing when there is no TL Flit.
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
