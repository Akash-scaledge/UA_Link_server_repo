`ifndef UPLI_CREDIT_RETURN_TEST_SV
`define UPLI_CREDIT_RETURN_TEST_SV

// ----------------------------------------------------------------------------
// upli_credit_return_test : [credit-ret] many requests on few credits
//   Same A -> B -> A path as upli_p2p_test, but every link has only
//   2 Request credits, 2 OrigData credits (one 2-beat Write), 1 WrRsp credit
//   and 1 RdRsp credit. A sends NUM_PAIRS (default 16) Reads + 2-beat Writes.
//   This only finishes if every agent gives its credits back.
//   Checks: A gets NUM_PAIRS WrRsp and NUM_PAIRS RdRsp, each with a tag it
//           sent, status OKAY, RdRsp 1 beat. PASS = UVM_ERROR : 0
//   Plusarg: +NUM_PAIRS=<n>
// ----------------------------------------------------------------------------
class upli_credit_return_test extends upli_p2p_test;

  `uvm_component_utils(upli_credit_return_test)

  int unsigned num_pairs = 16;

  function new(string name = "upli_credit_return_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    void'($value$plusargs("NUM_PAIRS=%d", num_pairs));
    // Link A0: A app originator -> TL-A completer
    m_tl_cfg.comp_cfg[0].max_number_of_pool_request_cmd_credit[0] = 2;
    m_tl_cfg.comp_cfg[0].max_number_of_pool_orig_data_credit[0]   = 2;
    m_cfg.orig_cfg[0].max_number_of_pool_wr_rsp_credit[0]         = 1;
    m_cfg.orig_cfg[0].max_number_of_pool_rd_rsp_credit[0]         = 1;
    // Link B1: TL-B originator -> B app completer
    m_cfg_b.comp_cfg[0].max_number_of_pool_request_cmd_credit[0]  = 2;
    m_cfg_b.comp_cfg[0].max_number_of_pool_orig_data_credit[0]    = 2;
    m_tl_cfg_b.orig_cfg[0].max_number_of_pool_wr_rsp_credit[0]    = 1;
    m_tl_cfg_b.orig_cfg[0].max_number_of_pool_rd_rsp_credit[0]    = 1;
    timeout = 20us + num_pairs * 1us;
  endfunction

  virtual task run_phase(uvm_phase phase);
    upli_hndshk_seq rd_seq;
    upli_wr_seq     wr_seq;
    ualink_upli_orignator_transaction r;
    int exp_wr[int];   // tag -> responses still expected
    int exp_rd[int];
    int unsigned got_wr, got_rd;

    phase.raise_objection(this);
    wait (m_cfg.upli_vif.upli_resetn === 1'b1);

    for (int i = 0; i < num_pairs; i++) begin
      rd_seq = upli_hndshk_seq::type_id::create($sformatf("rd_seq_%0d", i));
      wr_seq = upli_wr_seq::type_id::create($sformatf("wr_seq_%0d", i));
      rd_seq.start(m_env.upli_env.upli_orignator_agent[0].orig_sequencer);
      wr_seq.start(m_env.upli_env.upli_orignator_agent[0].orig_sequencer);
      exp_rd[int'(rd_seq.req.req_tag)]++;
      exp_wr[int'(wr_seq.req.req_tag)]++;
    end
    `uvm_info("UPLI_CREDIT_RET", $sformatf("A queued %0d Reads and %0d Writes for B", num_pairs, num_pairs), UVM_LOW)

    fork
      begin
        while (got_wr + got_rd < 2 * num_pairs) begin
          a_rsp_fifo.get(r);
          if (r.wr_rsp_vld) begin
            got_wr++;
            if (!exp_wr.exists(int'(r.wr_rsp_tag)) || exp_wr[int'(r.wr_rsp_tag)] == 0)
              `uvm_error("UPLI_CREDIT_RET", $sformatf("Unexpected WrRsp Tag=0x%0h", r.wr_rsp_tag))
            else
              exp_wr[int'(r.wr_rsp_tag)]--;
            if (r.wr_rsp_status !== 0)
              `uvm_error("UPLI_CREDIT_RET", $sformatf("WrRsp Tag=0x%0h Status=%0d, expected 0 (OKAY)", r.wr_rsp_tag, r.wr_rsp_status))
          end
          if (r.rd_rsp_vld) begin
            got_rd++;
            if (!exp_rd.exists(int'(r.rd_rsp_tag)) || exp_rd[int'(r.rd_rsp_tag)] == 0)
              `uvm_error("UPLI_CREDIT_RET", $sformatf("Unexpected RdRsp Tag=0x%0h", r.rd_rsp_tag))
            else
              exp_rd[int'(r.rd_rsp_tag)]--;
            if (r.rd_rsp_data.size() != 1)
              `uvm_error("UPLI_CREDIT_RET", $sformatf("RdRsp Tag=0x%0h has %0d beats, expected 1", r.rd_rsp_tag, r.rd_rsp_data.size()))
            if (r.rd_rsp_status !== 0)
              `uvm_error("UPLI_CREDIT_RET", $sformatf("RdRsp Tag=0x%0h Status=%0d, expected 0 (OKAY)", r.rd_rsp_tag, r.rd_rsp_status))
          end
        end
      end
      #(timeout);
    join_any
    disable fork;

    if (got_wr != num_pairs || got_rd != num_pairs)
      `uvm_error("UPLI_CREDIT_RET", $sformatf("Within %0t A got %0d/%0d WrRsp and %0d/%0d RdRsp: credits are not coming back",
                 timeout, got_wr, num_pairs, got_rd, num_pairs))
    else
      `uvm_info("UPLI_CREDIT_RET", $sformatf("%0d Reads and %0d Writes completed A -> B -> A on 2 Request credits per link",
                num_pairs, num_pairs), UVM_LOW)

    #100ns;
    phase.drop_objection(this);
  endtask: run_phase

endclass: upli_credit_return_test

`endif // UPLI_CREDIT_RETURN_TEST_SV
