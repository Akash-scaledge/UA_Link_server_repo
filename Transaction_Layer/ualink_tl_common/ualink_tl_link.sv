`ifndef UALINK_TL_LINK_SV
`define UALINK_TL_LINK_SV

// ----------------------------------------------------------------------------
// ualink_tl_link : one direction between two TLs, in place of DL and PL
//   Keeps the order, delivers one FLIT per clock, and logs every FLIT to
//   file_name ("" = no log). For negative tests it can invert one bit of a FLIT or
//   lose it: set corrupt_flit / drop_flit to the number of the FLIT (1 = first).
// ----------------------------------------------------------------------------
class ualink_tl_link extends uvm_component;

  `uvm_component_utils(ualink_tl_link)

  uvm_analysis_imp  #(ualink_tl_transaction, ualink_tl_link) flit_export;
  uvm_analysis_port #(ualink_tl_transaction) flit_ap;

  virtual ualink_upli_interface vif;
  string file_name = "";

  int unsigned corrupt_flit = 0;
  int unsigned corrupt_bit  = 0;
  int unsigned drop_flit    = 0;

  int unsigned n_in, n_out;

  protected ualink_tl_transaction q[$];
  protected int fd;

  function new(string name = "ualink_tl_link", uvm_component parent = null);
    super.new(name, parent);
    flit_export = new("flit_export", this);
    flit_ap     = new("flit_ap", this);
  endfunction

  virtual function void start_of_simulation_phase(uvm_phase phase);
    super.start_of_simulation_phase(phase);
    if (file_name == "") return;
    fd = $fopen(file_name, "w");
    if (fd == 0) begin
      `uvm_warning("TL_LINK", {"cannot write ", file_name})
      return;
    end
    $fdisplay(fd, "TL FLITs of %s, one per clock. M1/M0 = message indicator of the upper/lower half.", get_name());
    $fdisplay(fd, "Sectors left to right: upper half 15..8, lower half 7..0.\n");
    $fdisplay(fd, "%12s %6s  %2s %-71s  %2s %-71s", "Time(ns)", "FLIT", "M1", "Upper half", "M0", "Lower half");
  endfunction

  virtual function void write(ualink_tl_transaction t);
    q.push_back(t);
    n_in++;
  endfunction

  virtual function bit is_empty();
    return q.size() == 0;
  endfunction

  virtual function void reset();
    q.delete();
  endfunction

  protected function string half_s(logic [255:0] h);
    half_s = "";
    for (int s = 7; s >= 0; s--) begin
      half_s = {half_s, $sformatf("%08h", h[32*s +: 32])};
      if (s > 0) half_s = {half_s, " "};
    end
  endfunction

  virtual task run_phase(uvm_phase phase);
    ualink_tl_transaction t, c;
    string note;
    virtual ualink_upli_orignator_interface clk_vif = vif.get_orignator_if(0);
    fork
      forever begin
        @(negedge vif.upli_resetn);
        reset();
      end
    join_none
    forever begin
      // The clocking block event, not posedge upli_clk: a packet given to a UPLI driver
      // before its own clocking event would lose its first beat.
      @(clk_vif.upli_orignator_mon_cb);
      if (vif.upli_resetn !== 1'b1 || q.size() == 0) continue;
      t = q.pop_front();
      n_out++;
      note = "";
      if (n_out == corrupt_flit) begin
        $cast(c, t.clone());
        c.data_64B[0][corrupt_bit] = ~c.data_64B[0][corrupt_bit];
        t = c;
        note = $sformatf("  ** bit %0d inverted by the test", corrupt_bit);
      end
      if (n_out == drop_flit) note = "  ** lost by the test";
      if (fd != 0)
        $fdisplay(fd, "%12.3f %6d  %2b %s  %2b %s%s", $realtime / 1ns, n_out, t.msg_ind[1],
                  half_s(t.data_64B[0][511:256]), t.msg_ind[0], half_s(t.data_64B[0][255:0]), note);
      if (n_out != drop_flit) flit_ap.write(t);
    end
  endtask

  // End of test: this link carries snd -> rcv, back carries the credits rcv -> snd.
  // With both empty the credits must add up and no packet may be half received.
  virtual function void check_direction(ualink_tl_core snd, ualink_tl_core rcv, ualink_tl_link back);
    string s;
    if (rcv.rx_transactor.is_stopped()) return;    // already an error
    if (!is_empty() || !back.is_empty()) begin
      `uvm_info("TL_LINK", "FLITs still on the way at the end of the test; credits not checked", UVM_LOW)
      return;
    end
    if (rcv.rx_transactor.halves_owed() != 0)
      `uvm_error("TL_LINK", $sformatf("%0d data half-flit(s) of a packet never arrived", rcv.rx_transactor.halves_owed()))
    else if (snd.cfg.fc_enable && rcv.cfg.fc_enable) begin
      s = ualink_tl_credit_mgr::check_balance(snd.credit_mgr, rcv.credit_mgr);
      if (s != "") `uvm_error("TL_FC", {"credits do not add up:", s})
    end
  endfunction

  virtual function void final_phase(uvm_phase phase);
    super.final_phase(phase);
    if (fd != 0) $fclose(fd);
  endfunction

  virtual function void report_phase(uvm_phase phase);
    string see = "";
    super.report_phase(phase);
    if (file_name != "") see = {", see ", file_name};
    `uvm_info("TL_LINK", $sformatf("%0d FLIT(s) delivered%s", n_out, see), UVM_LOW)
  endfunction

endclass: ualink_tl_link

`endif // UALINK_TL_LINK_SV
