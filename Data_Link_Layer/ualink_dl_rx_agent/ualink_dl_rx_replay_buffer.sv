`ifndef UALINK_DL_RX_REPLAY_BUFFER_SV
`define UALINK_DL_RX_REPLAY_BUFFER_SV

// ----------------------------------------------------------------------------
// Rx replay buffer (spec 6.6.3.7): keeps every accepted payload flit until it is
// released to the unpacker and consumed. A flit is acknowledged when it enters this
// buffer, so the transmitter may have deleted its copy: nothing is ever dropped here.
//
// The unpacker consumes a flit in zero time, so normally the buffer is empty again at
// once. cfg.rx_consume_delay keeps every flit for some flit times, for tests.
//
// The specification does not say what happens when the buffer is full (open point
// Q17). More than cfg.rx_buffer_level entries are reported as an error.
// ----------------------------------------------------------------------------
class ualink_dl_rx_replay_buffer extends uvm_component;

  `uvm_component_utils(ualink_dl_rx_replay_buffer)

  uvm_analysis_imp  #(ualink_dl_flit, ualink_dl_rx_replay_buffer) in_imp;    // from rx_ctrl
  uvm_analysis_port #(ualink_dl_flit)                             out_ap;    // to the unpacker

  ualink_dl_config cfg;

  protected ualink_dl_flit m_flits[$];
  protected int unsigned   m_ages[$];      // flit times since the insertion
  protected bit            m_reported;

  int unsigned max_used;                   // statistics

  function new(string name = "ualink_dl_rx_replay_buffer", uvm_component parent = null);
    super.new(name, parent);
    in_imp = new("in_imp", this);
    out_ap = new("out_ap", this);
  endfunction

  virtual function void clear_state();
    if (m_flits.size() > 0)
      `uvm_info("DL_RXBUF", $sformatf("%0d accepted DL Flits were not consumed and are lost", m_flits.size()), UVM_LOW)
    m_flits.delete();
    m_ages.delete();
    m_reported = 0;
  endfunction

  virtual function int unsigned used();
    return m_flits.size();
  endfunction

  virtual function void write(ualink_dl_flit t);
    m_flits.push_back(t);
    m_ages.push_back(0);
    if (m_flits.size() > max_used) max_used = m_flits.size();
    if (m_flits.size() > cfg.rx_buffer_level && !m_reported) begin
      m_reported = 1;
      `uvm_error("DL_RXBUF", $sformatf("%0d DL Flits wait for the receiver (limit %0d). No flit is lost",
                                       m_flits.size(), cfg.rx_buffer_level))
    end
    release_flits();
  endfunction

  // Called by ualink_dl_slot_engine once per flit time, before new flits come in
  virtual function void next_slot();
    foreach (m_ages[i]) m_ages[i]++;
    release_flits();
  endfunction

  protected virtual function void release_flits();
    while (m_flits.size() > 0 && m_ages[0] >= cfg.rx_consume_delay) begin
      out_ap.write(m_flits[0]);            // returns when all TL Flits are delivered
      void'(m_flits.pop_front());
      void'(m_ages.pop_front());
    end
    if (m_flits.size() <= cfg.rx_buffer_level) m_reported = 0;
  endfunction

endclass: ualink_dl_rx_replay_buffer

`endif // UALINK_DL_RX_REPLAY_BUFFER_SV
