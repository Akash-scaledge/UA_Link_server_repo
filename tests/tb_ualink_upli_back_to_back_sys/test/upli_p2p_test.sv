`ifndef UPLI_P2P_TEST_SV
`define UPLI_P2P_TEST_SV

// ----------------------------------------------------------------------------
// upli_p2p_test : Accelerator A -> Accelerator B and back
//   A app originator sends one Read (64 B) and one Write (128 B, 2 beats).
//   Path:  A app orig -> TL-A completer -> TL-B originator -> B app completer
//   B app completer answers (auto_response), and the responses return:
//          B app comp -> TL-B originator -> TL-A completer -> A app originator
//   Checks: A gets a WrRsp with the write's tag and a RdRsp with the read's
//           tag and 1 data beat, both status OKAY. PASS = UVM_ERROR : 0
// ----------------------------------------------------------------------------
class upli_p2p_test extends ualink_upli_base_test;

  `uvm_component_utils(upli_p2p_test)

  uvm_tlm_analysis_fifo #(ualink_upli_orignator_transaction) a_rsp_fifo;
  time timeout = 3us;

  function new(string name = "upli_p2p_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    // Link A0: A app originator -> TL-A completer
    m_tl_cfg.comp_cfg[0].max_number_of_pool_request_cmd_credit[0] = 4;
    m_tl_cfg.comp_cfg[0].max_number_of_pool_orig_data_credit[0]   = 8;
    m_cfg.orig_cfg[0].max_number_of_pool_wr_rsp_credit[0]         = 4;   // A accepts responses
    m_cfg.orig_cfg[0].max_number_of_pool_rd_rsp_credit[0]         = 8;
    // Link B1: TL-B originator -> B app completer
    m_cfg_b.comp_cfg[0].max_number_of_pool_request_cmd_credit[0]  = 4;
    m_cfg_b.comp_cfg[0].max_number_of_pool_orig_data_credit[0]    = 8;
    m_cfg_b.comp_cfg[0].auto_response                             = 1;   // B answers
    m_tl_cfg_b.orig_cfg[0].max_number_of_pool_wr_rsp_credit[0]    = 4;   // TL-B accepts B's responses
    m_tl_cfg_b.orig_cfg[0].max_number_of_pool_rd_rsp_credit[0]    = 8;
    timeout    = 3us * m_sys_cfg.num_ports();   // [ports] a narrower port is slower
    a_rsp_fifo = new("a_rsp_fifo", this);
  endfunction

  virtual function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    m_env.upli_env.upli_orignator_agent[0].orig_driver.rsp_out_ap.connect(a_rsp_fifo.analysis_export);
  endfunction

  virtual task run_phase(uvm_phase phase);
    upli_hndshk_seq rd_seq;
    upli_wr_seq     wr_seq;
    ualink_upli_orignator_transaction r;
    bit got_wr, got_rd;

    phase.raise_objection(this);
    wait (m_cfg.upli_vif.upli_resetn === 1'b1);

    rd_seq = upli_hndshk_seq::type_id::create("rd_seq");
    wr_seq = upli_wr_seq::type_id::create("wr_seq");
    rd_seq.start(m_env.upli_env.upli_orignator_agent[0].orig_sequencer);
    wr_seq.start(m_env.upli_env.upli_orignator_agent[0].orig_sequencer);
    `uvm_info("UPLI_P2P", $sformatf("A sent Read Tag=0x%0h and Write Tag=0x%0h to B",
              rd_seq.req.req_tag, wr_seq.req.req_tag), UVM_LOW)

    fork
      begin
        repeat (2) begin
          a_rsp_fifo.get(r);
          if (r.wr_rsp_vld) begin
            got_wr = 1;
            `uvm_info("UPLI_P2P", $sformatf("A got WrRsp Tag=0x%0h Status=%0d at %0t", r.wr_rsp_tag, r.wr_rsp_status, $time), UVM_LOW)
            if (r.wr_rsp_tag !== wr_seq.req.req_tag)
              `uvm_error("UPLI_P2P", $sformatf("WrRsp Tag=0x%0h, expected 0x%0h", r.wr_rsp_tag, wr_seq.req.req_tag))
            if (r.wr_rsp_status !== 0)
              `uvm_error("UPLI_P2P", $sformatf("WrRsp Status=%0d, expected 0 (OKAY)", r.wr_rsp_status))
          end
          if (r.rd_rsp_vld) begin
            got_rd = 1;
            `uvm_info("UPLI_P2P", $sformatf("A got RdRsp Tag=0x%0h Status=%0d, %0d beat(s), Data[63:0]=0x%0h at %0t",
                      r.rd_rsp_tag, r.rd_rsp_status, r.rd_rsp_data.size(), r.rd_rsp_data[0][63:0], $time), UVM_LOW)
            if (r.rd_rsp_tag !== rd_seq.req.req_tag)
              `uvm_error("UPLI_P2P", $sformatf("RdRsp Tag=0x%0h, expected 0x%0h", r.rd_rsp_tag, rd_seq.req.req_tag))
            if (r.rd_rsp_data.size() != 1)
              `uvm_error("UPLI_P2P", $sformatf("RdRsp has %0d beats, expected 1 (64-byte read)", r.rd_rsp_data.size()))
            if (r.rd_rsp_status !== 0)
              `uvm_error("UPLI_P2P", $sformatf("RdRsp Status=%0d, expected 0 (OKAY)", r.rd_rsp_status))
          end
        end
      end
      #(timeout);
    join_any
    disable fork;

    if (!got_wr) `uvm_error("UPLI_P2P", $sformatf("No Write Response reached A within %0t", timeout))
    if (!got_rd) `uvm_error("UPLI_P2P", $sformatf("No Read Response reached A within %0t", timeout))
    if (got_wr && got_rd)
      `uvm_info("UPLI_P2P", "Read and Write completed A -> B -> A", UVM_LOW)

    #100ns;
    phase.drop_objection(this);
  endtask: run_phase

endclass: upli_p2p_test

`endif // UPLI_P2P_TEST_SV
