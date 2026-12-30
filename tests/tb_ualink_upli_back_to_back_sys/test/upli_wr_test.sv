`ifndef UPLI_WR_TEST_SV
`define UPLI_WR_TEST_SV

// ----------------------------------------------------------------------------
// upli_wr_test
//  - TL completer (link 0) releases 4 Request + 8 OrigData Pool credits
//  - checks the 4 handshake signals on link 0
//  - runs upli_wr_seq and checks on link 0:
//      ReqVld with ReqCmd=Write, OrigDataVld in the same cycle,
//      OrigDataOffset 0,1,.. on consecutive beats, OrigDataLast on the last,
//      and the same beats seen on the completer (TL) side
// PASS = UVM_ERROR : 0
// ----------------------------------------------------------------------------
class upli_wr_test extends ualink_upli_base_test;

  `uvm_component_utils(upli_wr_test)

  time timeout = 1us;

  function new(string name = "upli_wr_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    m_tl_cfg.comp_cfg[0].max_number_of_pool_request_cmd_credit[0] = 4;
    m_tl_cfg.comp_cfg[0].max_number_of_pool_orig_data_credit[0]   = 8;
  endfunction

  virtual task run_phase(uvm_phase phase);
    upli_wr_seq seq;
    virtual ualink_upli_orignator_interface o_vif;
    virtual ualink_upli_completer_interface c_vif;
    bit   hs_done, wr_done;
    int   beats, gap;
    bit [511:0] beat0;

    phase.raise_objection(this);
    o_vif = m_cfg.upli_vif.get_orignator_if(0);
    c_vif = m_cfg.upli_vif.get_completer_if(0);

    wait (m_cfg.upli_vif.upli_resetn === 1'b1);
    `uvm_info("UPLI_WR", $sformatf("Reset de-asserted at %0t", $time), UVM_LOW)

    // 1. Handshake on link 0
    fork
      begin
        wait (o_vif.orig_clk_req === 1 && o_vif.comp_clk_ack === 1 &&
              o_vif.comp_clk_req === 1 && o_vif.orig_clk_ack === 1);
        hs_done = 1;
      end
      #(timeout);
    join_any
    disable fork;
    if (!hs_done) `uvm_fatal("UPLI_WR", "Link 0 handshake did not complete")
    `uvm_info("UPLI_WR", $sformatf("Link 0 handshake complete at %0t", $time), UVM_LOW)

    // 2. Send the write
    seq = upli_wr_seq::type_id::create("seq");
    seq.start(m_env.upli_env.upli_orignator_agent[0].orig_sequencer);

    // 3. Check Request + OrigData on link 0
    fork
      begin
        @(posedge o_vif.upli_clk iff o_vif.req_valid === 1'b1);
        `uvm_info("UPLI_WR", $sformatf("ReqVld at %0t: ReqCmd=0x%0h ReqTag=0x%0h ReqNumBeats=%0d",
                  $time, o_vif.req_cmd, o_vif.req_tag, o_vif.req_num_beats), UVM_LOW)
        if (o_vif.req_cmd !== 6'h28)
          `uvm_error("UPLI_WR", $sformatf("Expected ReqCmd=0x28 (Write), got 0x%0h", o_vif.req_cmd))
        if (o_vif.orig_data_vld !== 1'b1)
          `uvm_error("UPLI_WR", "OrigDataVld is not asserted in the same cycle as ReqVld")
        beat0 = o_vif.orig_data;
        forever begin
          if (o_vif.orig_data_vld === 1'b1) begin
            `uvm_info("UPLI_WR", $sformatf("  OrigData beat at %0t: Offset=%0d Last=%b PortID=%0d Data[63:0]=0x%0h",
                      $time, o_vif.orig_data_offset, o_vif.orig_data_last, o_vif.orig_data_port_id, o_vif.orig_data[63:0]), UVM_LOW)
            if (o_vif.orig_data_offset !== beats[1:0])
              `uvm_error("UPLI_WR", $sformatf("OrigDataOffset=%0d, expected %0d", o_vif.orig_data_offset, beats))
            if (c_vif.orig_data_vld !== 1'b1 || c_vif.orig_data !== o_vif.orig_data)
              `uvm_error("UPLI_WR", "Completer (TL) side does not see the same OrigData beat")
            beats++;
            gap = 0;
            if (o_vif.orig_data_last === 1'b1) break;
          end
          else if (beats > 0) begin   // [ports] the other ports have their turns in between
            gap++;
            if (gap >= m_sys_cfg.num_ports())
              `uvm_error("UPLI_WR", "Gap between OrigData beats (one beat in every turn of the port)")
          end
          @(posedge o_vif.upli_clk);
        end
        wr_done = 1;
      end
      #(timeout);
    join_any
    disable fork;

    if (!wr_done)
      `uvm_error("UPLI_WR", $sformatf("Write not completed on link 0 within %0t. ReqCreditInitDone=%b OrigDataCreditInitDone=%b",
                 timeout, o_vif.req_credit_init_done, o_vif.orig_data_credit_init_done))
    else if (beats != seq.num_beats)
      `uvm_error("UPLI_WR", $sformatf("Saw %0d OrigData beats, expected %0d", beats, seq.num_beats))
    else
      `uvm_info("UPLI_WR", $sformatf("Write OK: Request + %0d OrigData beats on link 0, beat0[63:0]=0x%0h", beats, beat0[63:0]), UVM_LOW)

    #200ns;
    phase.drop_objection(this);
  endtask: run_phase

endclass: upli_wr_test

`endif // UPLI_WR_TEST_SV
