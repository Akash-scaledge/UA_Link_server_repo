`ifndef UALINK_DL_ERROR_TESTS_SV
`define UALINK_DL_ERROR_TESTS_SV

// ----------------------------------------------------------------------------
// One bit of the second DL Flit is flipped on the link. B reports one CRC error,
// delivers nothing after it, and works again after reinit().
// ----------------------------------------------------------------------------
class ualink_dl_crc_error_test extends ualink_dl_base_test;
  `uvm_component_utils(ualink_dl_crc_error_test)

  ualink_dl_tb_catcher catcher;

  function new(string name = "ualink_dl_crc_error_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual task traffic();
    catcher             = ualink_dl_tb_catcher::type_id::create("catcher");
    catcher.expected_id = "DL_RX_CRC";
    uvm_report_cb::add(null, catcher);
    env.link_ab.corrupt_nth = 2;

    // 40 TL Flits fill five DL Flits. The first one holds nine complete TL Flits.
    for (int k = 0; k < 40; k++) env.src_a.send_random();
    env.wait_idle();
    expect_count("CRC errors reported",        catcher.n_caught,                1);
    expect_count("CRC errors counted by B",    env.dl_b.rx_agent.gate.n_bad_crc, 1);
    expect_count("good DL Flits at B",         env.dl_b.rx_agent.gate.n_good,    1);
    expect_count("DL Flits dropped by B",      env.dl_b.rx_agent.gate.n_dropped, env.rec_a.flits.size() - 2);
    expect_count("TL Flits delivered by B",    env.sb_ab.n_matched,             9);
    if (!env.dl_b.is_halted()) `uvm_error("DL_COUNT", "B is not halted after the CRC error")

    // the other direction is not affected
    for (int k = 0; k < 5; k++) env.src_b.send_random();
    env.wait_idle();
    expect_count("TL Flits delivered by A",    env.sb_ba.n_matched,             5);

    env.sb_ab.clear_expected();
    env.reinit();
    for (int k = 0; k < 25; k++) env.src_a.send_random();
    for (int k = 0; k < 25; k++) env.src_b.send_random();
  endtask

  virtual function void check_results();
    expect_count("CRC errors at the end",             catcher.n_caught,     1);
    expect_count("TL Flits delivered by B at the end", env.sb_ab.n_matched, 9 + 25);
    expect_count("TL Flits delivered by A at the end", env.sb_ba.n_matched, 5 + 25);
    if (env.dl_b.is_halted()) `uvm_error("DL_COUNT", "B is still halted after reinit")
  endfunction
endclass: ualink_dl_crc_error_test

// ----------------------------------------------------------------------------
// TL items with no flit and with two flits are reported and skipped. The good
// items around them arrive.
// ----------------------------------------------------------------------------
class ualink_dl_adapter_error_test extends ualink_dl_base_test;
  `uvm_component_utils(ualink_dl_adapter_error_test)

  ualink_dl_tb_catcher catcher;

  function new(string name = "ualink_dl_adapter_error_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual task traffic();
    catcher             = ualink_dl_tb_catcher::type_id::create("catcher");
    catcher.expected_id = "DL_ADAPT";
    uvm_report_cb::add(null, catcher);

    env.src_a.send_random();
    env.src_a.send_bad_size(0);
    env.src_a.send_random();
    env.src_a.send_bad_size(2);
    env.src_a.send_random();
  endtask

  virtual function void check_results();
    expect_count("adapter errors reported",   catcher.n_caught,                    2);
    expect_count("TL items rejected",         env.dl_a.tx_agent.adapter.n_rejected, 2);
    expect_count("TL Flits delivered by B",   env.sb_ab.n_matched,                 3);
  endfunction
endclass: ualink_dl_adapter_error_test

`endif // UALINK_DL_ERROR_TESTS_SV
