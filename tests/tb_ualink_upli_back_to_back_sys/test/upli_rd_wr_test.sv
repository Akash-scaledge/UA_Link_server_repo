`ifndef UPLI_RD_WR_TEST_SV
`define UPLI_RD_WR_TEST_SV

// ----------------------------------------------------------------------------
// upli_rd_wr_test : APP originator -> TL completer on link 0
//   1. handshake
//   2. one 64-byte Read  (upli_hndshk_seq)
//   3. one 128-byte Write with 2 OrigData beats (upli_wr_seq)
// Every Request / OrigData beat on link 0 is printed. PASS = UVM_ERROR : 0
// Responses (read data, write response) are not implemented yet.
// ----------------------------------------------------------------------------
class upli_rd_wr_test extends ualink_upli_base_test;

  `uvm_component_utils(upli_rd_wr_test)

  time timeout = 2us;

  function new(string name = "upli_rd_wr_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    m_tl_cfg.comp_cfg[0].max_number_of_pool_request_cmd_credit[0] = 4;
    m_tl_cfg.comp_cfg[0].max_number_of_pool_orig_data_credit[0]   = 8;
  endfunction

  virtual task run_phase(uvm_phase phase);
    upli_hndshk_seq rd_seq;
    upli_wr_seq     wr_seq;
    virtual ualink_upli_orignator_interface o_vif;
    virtual ualink_upli_completer_interface c_vif;
    int  n_req, n_rd, n_wr, n_beats, exp_offset;
    bit  hs_done;

    phase.raise_objection(this);
    o_vif = m_cfg.upli_vif.get_orignator_if(0);
    c_vif = m_cfg.upli_vif.get_completer_if(0);

    wait (m_cfg.upli_vif.upli_resetn === 1'b1);
    fork
      begin
        wait (o_vif.orig_clk_req === 1 && o_vif.comp_clk_ack === 1 &&
              o_vif.comp_clk_req === 1 && o_vif.orig_clk_ack === 1);
        hs_done = 1;
      end
      #(timeout);
    join_any
    disable fork;
    if (!hs_done) `uvm_fatal("UPLI_RD_WR", "Link 0 handshake did not complete")
    `uvm_info("UPLI_RD_WR", $sformatf("Link 0 handshake complete at %0t", $time), UVM_LOW)

    // Queue a Read then a Write; the driver sends them once credits allow
    rd_seq = upli_hndshk_seq::type_id::create("rd_seq");
    wr_seq = upli_wr_seq::type_id::create("wr_seq");
    rd_seq.start(m_env.upli_env.upli_orignator_agent[0].orig_sequencer);
    wr_seq.start(m_env.upli_env.upli_orignator_agent[0].orig_sequencer);

    // Watch link 0 for 'timeout' and report every beat
    fork
      forever begin
        @(posedge o_vif.upli_clk);
        if (o_vif.req_valid === 1'b1) begin
          n_req++;
          `uvm_info("UPLI_RD_WR", $sformatf("REQ  @%0t  Cmd=0x%0h (%s)  Tag=0x%0h  Addr=0x%0h  Len=%0d  NumBeats=%0d  Port=%0d",
                    $time, o_vif.req_cmd, (o_vif.req_cmd == 6'h03) ? "READ" : (o_vif.req_cmd == 6'h28) ? "WRITE" : "OTHER",
                    o_vif.req_tag, o_vif.req_addr, o_vif.req_len, o_vif.req_num_beats, o_vif.req_port_id), UVM_LOW)
          if (o_vif.req_cmd == 6'h03) n_rd++;
          if (o_vif.req_cmd == 6'h28) begin
            n_wr++;
            exp_offset = 0;
            if (o_vif.orig_data_vld !== 1'b1)
              `uvm_error("UPLI_RD_WR", "Write: OrigDataVld not in the same cycle as ReqVld")
          end
          if (c_vif.req_valid !== 1'b1 || c_vif.req_tag !== o_vif.req_tag)
            `uvm_error("UPLI_RD_WR", "TL completer side does not see the same Request")
        end
        if (o_vif.orig_data_vld === 1'b1) begin
          n_beats++;
          `uvm_info("UPLI_RD_WR", $sformatf("DATA @%0t  Offset=%0d  Last=%b  ByteEn=0x%0h  Data[63:0]=0x%0h",
                    $time, o_vif.orig_data_offset, o_vif.orig_data_last, o_vif.orig_data_byte_en, o_vif.orig_data[63:0]), UVM_LOW)
          if (o_vif.orig_data_offset !== exp_offset[1:0])
            `uvm_error("UPLI_RD_WR", $sformatf("OrigDataOffset=%0d, expected %0d", o_vif.orig_data_offset, exp_offset))
          if (c_vif.orig_data_vld !== 1'b1 || c_vif.orig_data !== o_vif.orig_data)
            `uvm_error("UPLI_RD_WR", "TL completer side does not see the same OrigData beat")
          exp_offset++;
        end
      end
      #(timeout);
    join_any
    disable fork;

    `uvm_info("UPLI_RD_WR", $sformatf("Summary: %0d request(s) [%0d read, %0d write], %0d OrigData beat(s)",
              n_req, n_rd, n_wr, n_beats), UVM_LOW)
    if (n_rd != 1 || n_wr != 1 || n_beats != wr_seq.num_beats)
      `uvm_error("UPLI_RD_WR", $sformatf("Expected 1 read, 1 write and %0d data beats", wr_seq.num_beats))
    else
      `uvm_info("UPLI_RD_WR", "READ and WRITE requests delivered APP -> TL on link 0", UVM_LOW)

    phase.drop_objection(this);
  endtask: run_phase

endclass: upli_rd_wr_test

`endif // UPLI_RD_WR_TEST_SV
