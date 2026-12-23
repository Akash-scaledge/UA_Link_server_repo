`ifndef UALINK_DL_RANDOM_TEST_SV
`define UALINK_DL_RANDOM_TEST_SV

// Random data, message bits and gaps in both directions at once, long enough for
// the sequence number to wrap from 511 to 1.
class ualink_dl_random_test extends ualink_dl_base_test;
  `uvm_component_utils(ualink_dl_random_test)

  int unsigned min_dl_flits = 520;    // per direction

  function new(string name = "ualink_dl_random_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void configure_test();
    set_type_override_by_type(ualink_dl_tl_adapter::get_type(), ualink_dl_tb_data_msg_adapter::get_type());
    cfg.tl_in_warn_level = 512;       // bursts may pile up for a while
  endfunction

  virtual task traffic();
    env.src_a.msg_mode = UALINK_DL_TB_MSG_DATA;
    env.src_b.msg_mode = UALINK_DL_TB_MSG_DATA;
    fork
      one_direction(env.src_a, env.dl_a);
      one_direction(env.src_b, env.dl_b);
    join
  endtask

  protected virtual task one_direction(ualink_dl_dummy_tl_src src, ualink_dl_env dl);
    while (dl.tx_agent.packer.n_dl_flits < min_dl_flits) begin
      repeat ($urandom_range(16, 1)) src.send_random();
      // whole ticks and a part of a tick, so that flits arrive at any time
      #($urandom_range(20, 0) * cfg.tick_ps * 1ps + $urandom_range(cfg.tick_ps - 1, 1) * 1ps);
    end
  endtask

  virtual function void check_results();
    expect_count("TL Flits received by B", env.sb_ab.n_matched, env.src_a.n_sent);
    expect_count("TL Flits received by A", env.sb_ba.n_matched, env.src_b.n_sent);
    if (env.rec_a.flits.size() <= UALINK_DL_SEQ_MAX || env.rec_b.flits.size() <= UALINK_DL_SEQ_MAX)
      `uvm_error("DL_COUNT", "not enough DL Flits to wrap the sequence number")
  endfunction
endclass: ualink_dl_random_test

`endif // UALINK_DL_RANDOM_TEST_SV
