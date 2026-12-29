`ifndef UALINK_DL_RX_QUEUE_SV
`define UALINK_DL_RX_QUEUE_SV

`uvm_analysis_imp_decl(_dl_rxq_flit)
`uvm_analysis_imp_decl(_dl_rxq_rs)

// ----------------------------------------------------------------------------
// Input queue of the receiver in Release 2 mode. It keeps DL Flits, still unchecked,
// and RS indications in the order of arrival, each with its arrival time.
//
// pop() only returns what arrived before the current time. Something that arrives in
// the same time step as a slot boundary waits for the next slot, so the result does
// not depend on the order in which the simulator runs the two endpoints.
// ----------------------------------------------------------------------------
class ualink_dl_rx_queue extends uvm_component;

  `uvm_component_utils(ualink_dl_rx_queue)

  uvm_analysis_imp_dl_rxq_flit #(ualink_dl_flit,    ualink_dl_rx_queue) flit_imp;
  uvm_analysis_imp_dl_rxq_rs   #(ualink_dl_rs_item, ualink_dl_rx_queue) rs_imp;

  protected uvm_sequence_item m_items[$];
  protected realtime          m_times[$];
  protected int unsigned      m_n_payload;      // payload flits in the queue

  function new(string name = "ualink_dl_rx_queue", uvm_component parent = null);
    super.new(name, parent);
    flit_imp = new("flit_imp", this);
    rs_imp   = new("rs_imp", this);
  endfunction

  virtual function void clear_state();
    m_items.delete();
    m_times.delete();
    m_n_payload = 0;
  endfunction

  virtual function void write_dl_rxq_flit(ualink_dl_flit t);
    m_items.push_back(t);
    m_times.push_back($realtime);
    if (t.is_payload()) m_n_payload++;
  endfunction

  virtual function void write_dl_rxq_rs(ualink_dl_rs_item t);
    m_items.push_back(t);
    m_times.push_back($realtime);
  endfunction

  // Exactly one of flit and rs is set when it returns 1.
  virtual function bit pop(output ualink_dl_flit flit, output ualink_dl_rs_item rs);
    uvm_sequence_item item;
    flit = null;
    rs   = null;
    if (m_items.size() == 0 || m_times[0] >= $realtime) return 0;
    item = m_items.pop_front();
    void'(m_times.pop_front());
    if ($cast(flit, item)) begin
      if (flit.is_payload()) m_n_payload--;
    end
    else void'($cast(rs, item));
    return 1;
  endfunction

  // NOP Flits arrive all the time and do not count.
  virtual function bit is_idle();
    return m_n_payload == 0;
  endfunction

endclass: ualink_dl_rx_queue

`endif // UALINK_DL_RX_QUEUE_SV
