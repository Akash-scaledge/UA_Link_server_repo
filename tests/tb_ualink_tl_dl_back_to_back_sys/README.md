# TL and DL integration test bench

Runs the UPLI/TL tests with one `ualink_dl_env` below each TL:

```
App A - UPLI - TL-A - dl_a == DL Flits == dl_b - TL-B - UPLI - App B
```

This is a rehearsal on the branch `dl/tl_integration`. It changes no file of the UPLI
or the TL. In the DL it adds receive tests and coverage bins that are not on `dl/dev` yet;
the packing and checking code is the same.

## How it is connected

| File | Job |
|---|---|
| `env/ualink_tl_dl_link.sv` | replaces the TL's `ualink_tl_link`; sends its FLITs through the DL, converts them back to `ualink_tl_transaction`, and compares each one with what was sent |
| `env/ualink_tl_dl_env.sv` | extends `ualink_upli_basic_env`; creates `dl_a` and `dl_b`, connects them, and restarts them on a UPLI reset |
| `top/ualink_tl_dl_top.sv` | reuses `ualink_upli_top` and sets the factory override |

The TL still gets one FLIT per clock from the base class of the link, and still writes
`tl_A2B.log` and `tl_B2A.log`.

## Run

```
cd tests/tb_ualink_tl_dl_back_to_back_sys/sim
make regress                              # compile and run everything
make run UVM_TEST=ualink_tl_flit_test     # one test, after make comp
```

Expected: 13 lines `PASSED`, then `Seed 1: 0 of 13 runs failed`. The last run corrupts a DL
Flit on purpose and passes when the DL reports `DL_RX_CRC`.

The Makefile sets `UALINK_DL_TL_HAS_MSG_IND`, because this TL has `msg_ind`. The DL's own
test bench needs it too on this branch: `make regress TL_MSG_IND=1`.

## Status

- `make regress` passes on VCS with seeds 1 to 20, as reported by the DL team on
  24 December 2026.
- 12 tests with 3 seeds each pass on Verilator 5.054 with UVM 2017-1.0, the same as without
  the DL. Verilator needs small edits in the UPLI agents and tests; they were made in a
  temporary copy and are not in this branch.
- A reset while FLITs are on the way was tried once in that copy and works.

## Limits

- Release 1 has no replay. After a DL error the receiver stops until reset, so the TL waits
  forever for responses and credits.
- `ualink_tl_transaction` has no error field, so a FLIT the DL marks as bad could not be
  passed to the TL as such. Release 1 never marks one.
- The TL sends one FLIT per 10 ns clock and the DL is much faster, so most DL Flits are
  only partly filled here. Full DL Flits are covered by the DL's own tests.

## Keeping the branch up to date

To take over new DL or TL code, merge both sources into this branch and run
`make regress`:

```
git checkout dl/tl_integration
git merge origin/dl/dev
git merge origin/moba_12/18
```
