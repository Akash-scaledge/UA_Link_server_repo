`ifndef UPLI_HNDSHK_TEST_SV
`define UPLI_HNDSHK_TEST_SV

// ----------------------------------------------------------------------------
// upli_hndshk_test
//  1. Gives the link-0 TL completer 4 Request Pool credits on port 0.
//  2. Checks that all four handshake signals (OrigClkReq, CompClkAck,
//     CompClkReq, OrigClkAck) come up on link 0 and link 1.
//  3. Runs upli_hndshk_seq and checks that ReqVld is seen on link 0.
// PASS = no UVM_ERROR in the report summary.
// ----------------------------------------------------------------------------
class upli_hndshk_test extends ualink_upli_base_test;

  `uvm_component_utils(upli_hndshk_test)

  // Max time to wait for each step
  time hndshk_timeout = 1us;
  time req_timeout    = 1us;

  function new(string name = "upli_hndshk_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    // comp_cfg[0] is the config used by tl_env.tl_rx_agent (TL completer, link 0)
    m_tl_cfg.comp_cfg[0].max_number_of_pool_request_cmd_credit[0] = 4;
  endfunction

  // Waits until all 4 handshake signals of one link are high, or times out.
  virtual task check_link_handshake(int link);
    virtual ualink_upli_orignator_interface o_vif;
    bit done;
    o_vif = m_cfg.upli_vif.get_orignator_if(link);
    fork
      begin
        wait (o_vif.orig_clk_req === 1'b1 && o_vif.comp_clk_ack === 1'b1 &&
              o_vif.comp_clk_req === 1'b1 && o_vif.orig_clk_ack === 1'b1);
        done = 1;
      end
      #(hndshk_timeout);
    join_any
    disable fork;
    if (done)
      `uvm_info("UPLI_HNDSHK", $sformatf("Link %0d: connection handshake COMPLETE at %0t (OrigClkReq=1 CompClkAck=1 CompClkReq=1 OrigClkAck=1)", link, $time), UVM_LOW)
    else
      `uvm_error("UPLI_HNDSHK", $sformatf("Link %0d: handshake NOT complete after %0t: OrigClkReq=%b CompClkAck=%b CompClkReq=%b OrigClkAck=%b", link, hndshk_timeout, o_vif.orig_clk_req, o_vif.comp_clk_ack, o_vif.comp_clk_req, o_vif.orig_clk_ack))
  endtask

  virtual task run_phase(uvm_phase phase);
    upli_hndshk_seq seq;
    virtual ualink_upli_orignator_interface o_vif;
    bit seen;

    phase.raise_objection(this);

    // Wait for reset de-assertion
    wait (m_cfg.upli_vif.upli_resetn === 1'b1);
    `uvm_info("UPLI_HNDSHK", $sformatf("Reset de-asserted at %0t", $time), UVM_LOW)

    // Check handshake on both links in parallel
    fork
      check_link_handshake(0);
      check_link_handshake(1);
    join

    // Send one Read Request on link 0 and look for ReqVld on the wire
    o_vif = m_cfg.upli_vif.get_orignator_if(0);
    seq = upli_hndshk_seq::type_id::create("seq");
    seq.start(m_env.upli_env.upli_orignator_agent[0].orig_sequencer);

    fork
      begin
        @(posedge o_vif.upli_clk iff o_vif.req_valid === 1'b1);
        seen = 1;
      end
      #(req_timeout);
    join_any
    disable fork;

    if (seen)
      `uvm_info("UPLI_HNDSHK", $sformatf("Link 0: ReqVld seen at %0t (ReqCmd=0x%0h ReqPortID=%0d ReqTag=0x%0h)", $time, o_vif.req_cmd, o_vif.req_port_id, o_vif.req_tag), UVM_LOW)
    else
      `uvm_error("UPLI_HNDSHK", $sformatf("Link 0: no ReqVld within %0t after the sequence. ReqCreditInitDone=%b ReqCreditVld=%b", req_timeout, o_vif.req_credit_init_done, o_vif.req_credit_vld))

    #200ns;
    phase.drop_objection(this);
  endtask: run_phase

endclass: upli_hndshk_test

`endif // UPLI_HNDSHK_TEST_SV
