`ifndef UALINK_DL_TB_ACK_WATCH_SV
`define UALINK_DL_TB_ACK_WATCH_SV

`uvm_analysis_imp_decl(_dl_tb_sent)
`uvm_analysis_imp_decl(_dl_tb_arrived)
`uvm_analysis_imp_decl(_dl_tb_ack_sent)
`uvm_analysis_imp_decl(_dl_tb_ack_arrived)

// ----------------------------------------------------------------------------
// Checks the Acks of one payload direction, only from what is seen on the link:
//   - an Ack names the last payload flit that arrived, at most one flit behind
//   - an Ack never names a flit that did not arrive, and never goes back
//   - the transmitter never has more unacknowledged flits than its buffer holds
//
// It counts flits and reads the header bits itself. It has no access to the DL and uses
// none of its sequence number functions. Valid for links without errors only;
// with replay ualink_dl_llr_checker checks the Acks.
// ----------------------------------------------------------------------------
class ualink_dl_tb_ack_watch extends uvm_component;

  `uvm_component_utils(ualink_dl_tb_ack_watch)

  uvm_analysis_imp_dl_tb_sent        #(ualink_dl_flit, ualink_dl_tb_ack_watch) sent_imp;
  uvm_analysis_imp_dl_tb_arrived     #(ualink_dl_flit, ualink_dl_tb_ack_watch) arrived_imp;
  uvm_analysis_imp_dl_tb_ack_sent    #(ualink_dl_flit, ualink_dl_tb_ack_watch) ack_sent_imp;
  uvm_analysis_imp_dl_tb_ack_arrived #(ualink_dl_flit, ualink_dl_tb_ack_watch) ack_arrived_imp;

  int unsigned depth;
  bit          enable = 1;           // 0 for tests with a scripted partner

  int unsigned n_sent, n_arrived;    // payload flits since both ends became active
  int unsigned n_acked;              // covered by the last Ack that was sent
  int unsigned n_acked_back;         // covered by the last Ack that arrived
  int unsigned max_outstanding;
  int unsigned n_checked;

  protected bit m_active;

  function new(string name = "ualink_dl_tb_ack_watch", uvm_component parent = null);
    super.new(name, parent);
    sent_imp        = new("sent_imp", this);
    arrived_imp     = new("arrived_imp", this);
    ack_sent_imp    = new("ack_sent_imp", this);
    ack_arrived_imp = new("ack_arrived_imp", this);
  endfunction

  virtual function void set_active(bit active);
    if (active == m_active) return;
    m_active     = active;
    n_sent       = 0;
    n_arrived    = 0;
    n_acked      = 0;
    n_acked_back = 0;
  endfunction

  protected function bit is_payload(ualink_dl_flit t);
    return t.raw[626][4];
  endfunction

  // Number of flits covered by the Ack in t, or -1 without an Ack. Flit 1 has number 1,
  // flit 511 number 511, flit 512 number 1; 511 is also sent before the first flit.
  protected function int covered(ualink_dl_flit t, int unsigned last);
    int number = {t.raw[626][3:0], t.raw[625][7:3]};
    int count;
    if (t.raw[626][7:5] != 3'b010) return -1;
    count = (last / 511) * 511 + number % 511;             // same round as the last one
    if (count + 255 < int'(last)) count += 511;            // next round
    else if (count > int'(last) + 256) count -= 511;       // the round before
    return count;
  endfunction

  virtual function void write_dl_tb_sent(ualink_dl_flit t);
    if (!m_active || !enable || !is_payload(t)) return;
    n_sent++;
    if (n_sent - n_acked_back > max_outstanding) max_outstanding = n_sent - n_acked_back;
    if (n_sent - n_acked_back > depth)
      `uvm_error("DL_WATCH", $sformatf("%0d payload flits are not acknowledged, the buffer holds %0d",
                                       n_sent - n_acked_back, depth))
  endfunction

  virtual function void write_dl_tb_arrived(ualink_dl_flit t);
    if (m_active && enable && is_payload(t)) n_arrived++;
  endfunction

  virtual function void write_dl_tb_ack_sent(ualink_dl_flit t);
    int count = covered(t, n_acked);
    if (!m_active || !enable || count == -1) return;
    n_checked++;
    if (count > int'(n_arrived))
      `uvm_error("DL_WATCH", $sformatf("Ack for payload flit %0d, only %0d arrived. %s", count, n_arrived, t.convert2string()))
    else if (count + 1 < int'(n_arrived))
      `uvm_error("DL_WATCH", $sformatf("Ack for payload flit %0d, but %0d arrived. %s", count, n_arrived, t.convert2string()))
    if (count < int'(n_acked))
      `uvm_error("DL_WATCH", $sformatf("Ack goes back from payload flit %0d to %0d. %s", n_acked, count, t.convert2string()))
    n_acked = count;
  endfunction

  virtual function void write_dl_tb_ack_arrived(ualink_dl_flit t);
    int count = covered(t, n_acked_back);
    if (m_active && enable && count > int'(n_acked_back)) n_acked_back = count;
  endfunction

endclass: ualink_dl_tb_ack_watch

`endif // UALINK_DL_TB_ACK_WATCH_SV
