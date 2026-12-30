`ifndef UALINK_UPLI_TDM_CHECKER_SV
`define UALINK_UPLI_TDM_CHECKER_SV

// ----------------------------------------------------------------------------
// [ports] ualink_upli_tdm_checker : the turns of the ports on one UPLI link (spec 2.5)
//
//   Looks only at the signals. In every clock one port has its turn, 0, 1, .., N-1, 0, ..
//   The first valid beat sets which port that is, and every later valid beat must carry
//   the PortID whose turn it is. Request and OrigData have the same turns, RdRsp and
//   WrRsp each have their own.
//
//   Also (spec 2.7.8):
//     - OrigData beat 0 is in the clock of its Request
//     - a burst (OrigData, multi-beat RdRsp) uses every turn of its port, as many
//       beats as ReqNumBeats / RdRspNumBeats say (the scoreboard checks the Last bits)
//
//   Errors are `uvm_error with ID UPLI_TDM.
//   n_overlap counts the clocks in which a port sent a beat while the burst of another
//   port was not finished, so a test can see that the ports really share the link.
// ----------------------------------------------------------------------------
class ualink_upli_tdm_checker extends uvm_component;

  `uvm_component_utils(ualink_upli_tdm_checker)

  // Set by the env
  virtual ualink_upli_orignator_interface vif;   // sees all channels of the link
  int unsigned num_ports = 1;
  string       link_name = "?";

  int unsigned n_beats[3][4];                    // [channel][port]: OrigData, WrRsp, RdRsp
  int unsigned n_req[4];
  int unsigned n_overlap;

  // turns: 0 = Request and OrigData, 1 = WrRsp, 2 = RdRsp
  protected bit          m_set[3];
  protected int unsigned m_turn[3];
  protected int unsigned m_wr_left[4], m_rd_left[4];   // beats that the burst of a port still needs

  function new(string name = "ualink_upli_tdm_checker", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  protected function void err(string msg);
    `uvm_error("UPLI_TDM", $sformatf("Link %s: %s", link_name, msg))
  endfunction

  // A valid beat on a channel with turns g
  protected function void check_turn(int g, string channel, int unsigned port);
    if (port >= num_ports)
      err($sformatf("%s with PortID %0d, the station has %0d port(s)", channel, port, num_ports));
    else if (!m_set[g]) begin
      m_set[g]  = 1;
      m_turn[g] = port;
    end
    else if (port != m_turn[g])
      err($sformatf("%s with PortID %0d in the turn of port %0d (spec 2.5)", channel, port, m_turn[g]));
  endfunction

  virtual task run_phase(uvm_phase phase);
    forever begin
      // At the clock edge the clocking block still holds the values of the clock before, for
      // all signals alike
      @(posedge vif.upli_clk);
      if (vif.upli_resetn !== 1'b1) begin
        m_set     = '{default: 0};
        m_wr_left = '{default: 0};
        m_rd_left = '{default: 0};
      end
      else check_clock();
    end
  endtask

  // 1 = the burst of a port other than p is not finished
  protected function bit others_open(int unsigned left[4], int unsigned p);
    foreach (left[i]) if (i != p && left[i] != 0) return 1;
    return 0;
  endfunction

  protected virtual function void check_clock();
    bit       req  = (vif.upli_orignator_mon_cb.req_valid     === 1'b1);
    bit       data = (vif.upli_orignator_mon_cb.orig_data_vld === 1'b1);
    bit       wr   = (vif.upli_orignator_mon_cb.wr_rsp_vld    === 1'b1);
    bit       rd   = (vif.upli_orignator_mon_cb.rd_rsp_vld    === 1'b1);
    bit [1:0] p;

    if (req) begin
      p = vif.upli_orignator_mon_cb.req_port_id;
      check_turn(0, "Request", p);
      n_req[p]++;
      if (vif.upli_orignator_mon_cb.req_cmd[5]) begin
        if (!data || vif.upli_orignator_mon_cb.orig_data_port_id != p)
          err($sformatf("Request with data on port %0d without its OrigData beat 0 in the same clock (spec 2.7.8)", p));
        if (m_wr_left[p] != 0)
          err($sformatf("Request with data on port %0d before the OrigData of the last one is complete (spec 2.7.8)", p));
        m_wr_left[p] = vif.upli_orignator_mon_cb.req_num_beats + 1;
      end
    end
    if (m_set[0] && m_wr_left[m_turn[0]] != 0 && !data)
      err($sformatf("no OrigData in the turn of port %0d, but its Write is not complete (spec 2.7.8)", m_turn[0]));
    if (data) begin
      p = vif.upli_orignator_mon_cb.orig_data_port_id;
      check_turn(0, "OrigData", p);
      n_beats[0][p]++;
      if (others_open(m_wr_left, p)) n_overlap++;
      if (m_wr_left[p] != 0) m_wr_left[p]--;
    end

    if (wr) begin
      p = vif.upli_orignator_mon_cb.wr_rsp_port_id;
      check_turn(1, "WrRsp", p);
      n_beats[1][p]++;
    end

    if (m_set[2] && m_rd_left[m_turn[2]] != 0 && !rd)
      err($sformatf("no RdRsp in the turn of port %0d, but its burst is not complete (spec 2.7.8)", m_turn[2]));
    if (rd) begin
      p = vif.upli_orignator_mon_cb.rd_rsp_port_id;
      check_turn(2, "RdRsp", p);
      n_beats[2][p]++;
      if (others_open(m_rd_left, p)) n_overlap++;
      if (m_rd_left[p] != 0) m_rd_left[p]--;
      else                   m_rd_left[p] = vif.upli_orignator_mon_cb.rd_rsp_num_beats;
    end

    foreach (m_turn[g]) m_turn[g] = (m_turn[g] + 1) % num_ports;
  endfunction

endclass: ualink_upli_tdm_checker

`endif // UALINK_UPLI_TDM_CHECKER_SV
