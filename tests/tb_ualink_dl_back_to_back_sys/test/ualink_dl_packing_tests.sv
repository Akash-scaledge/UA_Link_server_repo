`ifndef UALINK_DL_PACKING_TESTS_SV
`define UALINK_DL_PACKING_TESTS_SV

// ----------------------------------------------------------------------------
// Directed tests with exact expected DL Flits. All TL Flits are given to the DL
// at once, so the packer finds one on every tick and the packing is fixed.
// The expected values come from a separate Python model of spec section 6.3.
// ----------------------------------------------------------------------------

// One TL Flit: placed in TL Flit[0] of segment 0, the rest is zero
class ualink_dl_single_flit_test extends ualink_dl_base_test;
  `uvm_component_utils(ualink_dl_single_flit_test)

  function new(string name = "ualink_dl_single_flit_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual task traffic();
    env.src_a.send(ramp());
  endtask

  virtual function void check_results();
    expect_count("DL Flits sent by A", env.rec_a.flits.size(), 1);
    expect_count("TL Flits received by B", env.sb_ab.n_matched, 1);
    env.rec_a.expect_flit(1, 40'h10_00_00_00_00, 24'h00_01_10, 32'hcf_a0_05_09);
  endfunction
endclass: ualink_dl_single_flit_test

// Two TL Flits fill segment 0
class ualink_dl_two_flit_test extends ualink_dl_base_test;
  `uvm_component_utils(ualink_dl_two_flit_test)

  function new(string name = "ualink_dl_two_flit_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual task traffic();
    for (int k = 0; k < 2; k++) env.src_a.send(ramp(16*k));
  endtask

  virtual function void check_results();
    expect_count("DL Flits sent by A", env.rec_a.flits.size(), 1);
    expect_count("TL Flits received by B", env.sb_ab.n_matched, 2);
    env.rec_a.expect_flit(1, 40'h90_00_00_00_00, 24'h00_01_10, 32'hc9_43_5c_fc);
  endfunction
endclass: ualink_dl_two_flit_test

// Ten TL Flits need 160 sectors, so three are carried into a second DL Flit
class ualink_dl_carry_test extends ualink_dl_base_test;
  `uvm_component_utils(ualink_dl_carry_test)

  function new(string name = "ualink_dl_carry_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual task traffic();
    for (int k = 0; k < 10; k++) env.src_a.send(ramp(16*k));
  endtask

  virtual function void check_results();
    expect_count("DL Flits sent by A", env.rec_a.flits.size(), 2);
    expect_count("TL Flits received by B", env.sb_ab.n_matched, 10);
    env.rec_a.expect_flit(1, 40'h90_90_90_90_90, 24'h00_01_10, 32'he3_95_ed_70);
    env.rec_a.expect_flit(2, 40'h00_00_00_00_00, 24'h00_02_10, 32'h0c_50_4a_e1);
  endfunction
endclass: ualink_dl_carry_test

// 157 TL Flits have 16 x 157 sectors and fill exactly 16 DL Flits
class ualink_dl_full_rate_test extends ualink_dl_base_test;
  `uvm_component_utils(ualink_dl_full_rate_test)

  function new(string name = "ualink_dl_full_rate_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void configure_test();
    cfg.tl_in_warn_level = 256;     // 157 TL Flits wait at the start on purpose
  endfunction

  virtual task traffic();
    for (int k = 0; k < 157; k++) env.src_a.send({64{8'(k)}});
  endtask

  virtual function void check_results();
    expect_count("DL Flits sent by A", env.rec_a.flits.size(), 16);
    expect_count("TL Flits received by B", env.sb_ab.n_matched, 157);
    env.rec_a.expect_flit( 1, 40'h90_90_90_90_90, 24'h00_01_10, 32'hb4_f1_32_24);
    env.rec_a.expect_flit( 2, 40'h90_90_90_90_90, 24'h00_02_10, 32'h58_03_65_05);
    env.rec_a.expect_flit( 3, 40'h90_90_90_90_90, 24'h00_03_10, 32'hb0_ec_c6_8d);
    env.rec_a.expect_flit( 4, 40'h90_90_90_90_90, 24'h00_04_10, 32'h7f_9f_01_79);
    env.rec_a.expect_flit( 5, 40'h90_90_90_90_90, 24'h00_05_10, 32'h04_f2_3d_1f);
    env.rec_a.expect_flit( 6, 40'h90_90_90_10_90, 24'h00_06_10, 32'h60_53_5c_43);
    env.rec_a.expect_flit( 7, 40'h90_90_90_90_90, 24'h00_07_10, 32'h34_95_a8_65);
    env.rec_a.expect_flit( 8, 40'h90_90_90_90_90, 24'h00_08_10, 32'h4a_cf_5e_f4);
    env.rec_a.expect_flit( 9, 40'h90_90_90_90_90, 24'h00_09_10, 32'h77_60_a8_56);
    env.rec_a.expect_flit(10, 40'h90_90_90_90_90, 24'h00_0a_10, 32'haf_91_50_25);
    env.rec_a.expect_flit(11, 40'h90_90_90_90_10, 24'h00_0b_10, 32'he9_1a_ff_b7);
    env.rec_a.expect_flit(12, 40'h90_90_90_90_90, 24'h00_0c_10, 32'h9e_82_c2_9f);
    env.rec_a.expect_flit(13, 40'h90_90_90_90_90, 24'h00_0d_10, 32'h8b_85_e4_4b);
    env.rec_a.expect_flit(14, 40'h90_90_90_90_90, 24'h00_0e_10, 32'h8a_ba_a0_25);
    env.rec_a.expect_flit(15, 40'h90_90_90_90_90, 24'h00_0f_10, 32'h90_2c_7e_56);
    env.rec_a.expect_flit(16, 40'h90_90_90_90_10, 24'h00_10_10, 32'h28_94_d3_36);
  endfunction
endclass: ualink_dl_full_rate_test

// One TL Flit whose lower half is a message half-flit (M0 = 1)
class ualink_dl_msg_bits_test extends ualink_dl_base_test;
  `uvm_component_utils(ualink_dl_msg_bits_test)

  function new(string name = "ualink_dl_msg_bits_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void configure_test();
    set_type_override_by_type(ualink_dl_tl_adapter::get_type(), ualink_dl_tb_lower_msg_adapter::get_type());
  endfunction

  virtual task traffic();
    env.src_a.msg_mode = UALINK_DL_TB_MSG_LOWER;
    env.src_a.send(ramp());
  endtask

  virtual function void check_results();
    expect_count("DL Flits sent by A", env.rec_a.flits.size(), 1);
    expect_count("TL Flits received by B", env.sb_ab.n_matched, 1);
    env.rec_a.expect_flit(1, 40'h14_00_00_00_00, 24'h00_01_10, 32'hf5_3e_9a_97);
  endfunction
endclass: ualink_dl_msg_bits_test

`endif // UALINK_DL_PACKING_TESTS_SV
