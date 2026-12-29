`ifndef UALINK_DL_TB_SCOREBOARD_SV
`define UALINK_DL_TB_SCOREBOARD_SV

`uvm_analysis_imp_decl(_dl_tb_exp)
`uvm_analysis_imp_decl(_dl_tb_act)

// End-to-end check of one direction: every TL Flit arrives once, in order, with
// the same data and message bits.
class ualink_dl_tb_scoreboard extends uvm_component;

  `uvm_component_utils(ualink_dl_tb_scoreboard)

  uvm_analysis_imp_dl_tb_exp #(ualink_dl_tl_flit, ualink_dl_tb_scoreboard) exp_imp;
  uvm_analysis_imp_dl_tb_act #(ualink_dl_tl_flit, ualink_dl_tb_scoreboard) act_imp;

  protected ualink_dl_tl_flit m_expected[$];

  protected int unsigned m_marked;      // oldest expected flits that a link down may lose

  int unsigned n_lost;                  // dropped by drop_marked()
  int unsigned n_matched;
  int unsigned n_mismatched;

  function new(string name = "ualink_dl_tb_scoreboard", uvm_component parent = null);
    super.new(name, parent);
    exp_imp = new("exp_imp", this);
    act_imp = new("act_imp", this);
  endfunction

  virtual function void write_dl_tb_exp(ualink_dl_tl_flit t);
    m_expected.push_back(t);
  endfunction

  virtual function void write_dl_tb_act(ualink_dl_tl_flit t);
    ualink_dl_tl_flit exp;
    if (m_expected.size() == 0) begin
      n_mismatched++;
      `uvm_error("DL_SB", {"unexpected ", t.convert2string()})
      return;
    end
    exp = m_expected.pop_front();
    if (m_marked > 0) m_marked--;
    if (t.data != exp.data || t.msg != exp.msg || t.err != exp.err) begin
      n_mismatched++;
      `uvm_error("DL_SB", {"mismatch\n  received ", t.convert2string(), "\n  expected ", exp.convert2string()})
    end
    else n_matched++;
  endfunction

  virtual function int unsigned n_missing();
    return m_expected.size();
  endfunction

  // Forget what was lost on purpose (error tests).
  virtual function void clear_expected();
    m_expected.delete();
    m_marked = 0;
  endfunction

  // Link down in Release 2: the transmitter drops what it has accepted. Some of it can
  // still arrive, so it is only marked here and dropped when the receiver is down too.
  virtual function void mark_lost();
    m_marked = m_expected.size();
  endfunction

  virtual function void drop_marked();
    n_lost += m_marked;
    repeat (m_marked) void'(m_expected.pop_front());
    m_marked = 0;
  endfunction

  virtual function void check_phase(uvm_phase phase);
    super.check_phase(phase);
    if (m_expected.size() != 0)
      `uvm_error("DL_SB", $sformatf("%0d TL Flits never arrived", m_expected.size()))
  endfunction

  virtual function void report_phase(uvm_phase phase);
    super.report_phase(phase);
    `uvm_info("DL_SB", $sformatf("%0d TL Flits matched, %0d mismatched", n_matched, n_mismatched), UVM_LOW)
  endfunction

endclass: ualink_dl_tb_scoreboard

`endif // UALINK_DL_TB_SCOREBOARD_SV
