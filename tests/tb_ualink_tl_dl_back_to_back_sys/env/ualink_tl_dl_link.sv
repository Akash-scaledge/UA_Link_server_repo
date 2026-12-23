`ifndef UALINK_TL_DL_LINK_SV
`define UALINK_TL_DL_LINK_SV

// ----------------------------------------------------------------------------
// Replaces ualink_tl_link: one direction between two TLs, now through the DL.
//
//   sending TL -> write() -> to_dl_ap -> DL ... DL -> from_dl_imp -> receiving TL
//
// The base class stays in use behind the DL. It gives the receiving TL one FLIT per
// clock, as the UPLI drivers need, and writes the log file. Every FLIT that comes
// out of the DL is compared with the FLIT that went in.
// ----------------------------------------------------------------------------
class ualink_tl_dl_link extends ualink_tl_link;

  `uvm_component_utils(ualink_tl_dl_link)

  uvm_analysis_port #(ualink_tl_transaction)                 to_dl_ap;
  uvm_analysis_imp_tl_dl #(ualink_dl_tl_flit, ualink_tl_dl_link) from_dl_imp;

  int unsigned n_through_dl;

  protected ualink_tl_transaction m_in_dl[$];    // sent to the DL, not back yet

  function new(string name = "ualink_tl_dl_link", uvm_component parent = null);
    super.new(name, parent);
    to_dl_ap    = new("to_dl_ap", this);
    from_dl_imp = new("from_dl_imp", this);
  endfunction

  // from the sending TL
  virtual function void write(ualink_tl_transaction t);
    m_in_dl.push_back(t);
    to_dl_ap.write(t);
  endfunction

  // from the receiving DL
  virtual function void write_tl_dl(ualink_dl_tl_flit f);
    ualink_tl_transaction t = to_tl(f);
    ualink_tl_transaction sent;
    if (m_in_dl.size() == 0) begin
      `uvm_error("TL_DL", {"the DL delivered a FLIT that no TL sent: ", f.convert2string()})
      return;
    end
    sent = m_in_dl.pop_front();
    if (t.data_64B[0] !== sent.data_64B[0] || t.msg_ind != sent.msg_ind)
      `uvm_error("TL_DL", $sformatf("FLIT %0d changed in the DL: sent msg=%02b 0x%0128h, received msg=%02b 0x%0128h",
                                    n_through_dl + 1, sent.msg_ind, sent.data_64B[0], t.msg_ind, t.data_64B[0]))
    n_through_dl++;
    super.write(t);
  endfunction

  // DL format -> TL format. The DL's adapter does the other direction.
  virtual function ualink_tl_transaction to_tl(ualink_dl_tl_flit f);
    ualink_tl_transaction t = ualink_tl_transaction::type_id::create("flit");
    t.data_64B    = new[1];
    t.data_64B[0] = f.data;
    t.msg_ind     = f.msg;
    if (f.err) `uvm_error("TL_DL", "the DL marked a FLIT as bad; the TL has no field for that")
    return t;
  endfunction

  virtual function int unsigned num_in_dl();
    return m_in_dl.size();
  endfunction

  virtual function bit is_empty();
    return super.is_empty() && m_in_dl.size() == 0;
  endfunction

  virtual function void reset();
    super.reset();
    m_in_dl.delete();
  endfunction

endclass: ualink_tl_dl_link

`endif // UALINK_TL_DL_LINK_SV
