# TL and DL integration test bench

Runs the UPLI/TL tests with one `ualink_dl_env` below each TL:

```
App A - UPLI - TL-A - dl_a == DL Flits == dl_b - TL-B - UPLI - App B
```

This is a rehearsal on the branches `dl/tl_integration` and `dl/release2`. It changes no file of the UPLI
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

### With DL Release 2

```
make regress_r2                           # compile and run everything with replay
make run UVM_TEST=ualink_tl_bidir_rand_test SIM_ARGS="+DL_RELEASE2 +DL_CORRUPT_RATE=50"
```

Expected: 25 lines `PASSED`, then `Release 2, seed 1: 0 of 25 runs failed`. These are the 12
tests without errors, 11 tests with CRC errors in 5% of all DL Flits, and two tests with one
corrupted DL Flit that has to be replayed once.

| Option | Meaning |
|---|---|
| `+DL_RELEASE2` | `cfg.llr_enable = 1` at both ends, and the codeword link model of the DL test bench |
| `+DL_CORRUPT_RATE=<n>` | CRC errors in n of 1000 DL Flits, both directions |
| `+DL_CORRUPT_FLIT=<n>` | a CRC error in payload flit n of A to B |
| `+DL_DELAY=<n>` | n more flit times on the link, default 2 |

`upli_parity_test` allows 600 ns for each of its checks. A recovery that needs a second
Replay Request can take longer, so this test runs with one corrupted flit and not with 5%.

## Status

- `make regress` passes on VCS with seeds 1 to 20, as reported by the DL team on
  24 December 2026.
- 12 tests with 3 seeds each pass on Verilator 5.054 with UVM 2017-1.0, the same as without
  the DL. Verilator needs small edits in the UPLI agents and tests; they were made in a
  temporary copy and are not in this branch.
- Release 2: 12 tests with seeds 1 to 10 pass on the same Verilator setup without errors and
  with one corrupted DL Flit, and 11 tests with 5% CRC errors. Not run on VCS yet.
- A reset while FLITs are on the way was tried once in that copy and works.

## Limits

- Release 2 uses the DL queue, because `flit_ap` of this TL cannot be refused. So the TL is
  not stalled during a replay (spec 6.6.1). `ualink_dl_env.tl_put_export` can refuse a FLIT
  and is ready for a TL that supports it; it is tested in the DL's own bench only.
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
