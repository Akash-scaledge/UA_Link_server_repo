`ifndef UALINK_DL_REPLAY_BUFFER_SV
`define UALINK_DL_REPLAY_BUFFER_SV

// One payload in the Tx replay buffer
class ualink_dl_replay_entry extends uvm_object;

  ualink_dl_flit flit;         // sectors and segment headers; flit header and CRC are 0
  bit [8:0]      seq_no;       // valid once the entry is committed
  int unsigned   n_tl;         // TL Flits that end in this DL Flit

  `uvm_object_utils(ualink_dl_replay_entry)

  function new(string name = "ualink_dl_replay_entry");
    super.new(name);
  endfunction

endclass: ualink_dl_replay_entry

// ----------------------------------------------------------------------------
// Tx replay buffer (spec 6.6.3.6): keeps every payload flit until it is acknowledged.
//
// Life of an entry:
//   free -> reserved      reserve(), before the packer takes the first TL Flit
//        -> ready         set_ready(), packed, waits for its first transmission
//        -> outstanding   commit(), first transmission; now it gets its number
//        -> free          retire(), acknowledged
// At most one entry is reserved or ready. release() gives an unused one back.
//
// A replay walks over the outstanding entries: start_replay(), then next_replay() until
// n_to_replay() is 0. It changes no entry.
//
// Only outstanding entries are in "TxReplay" in the words of the specification.
// The buffer is called by ualink_dl_tx_ctrl only.
// ----------------------------------------------------------------------------
class ualink_dl_replay_buffer extends uvm_component;

  `uvm_component_utils(ualink_dl_replay_buffer)

  typedef enum { NEXT_NONE, NEXT_RESERVED, NEXT_READY } next_state_e;

  ualink_dl_config cfg;

  protected ualink_dl_replay_entry m_out[$];       // outstanding, oldest first
  protected ualink_dl_replay_entry m_next;         // reserved or ready
  protected next_state_e           m_next_state;

  protected int unsigned           m_pos;          // next entry to replay
  protected bit                    m_replaying;

  int unsigned max_outstanding;                    // statistics

  function new(string name = "ualink_dl_replay_buffer", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void clear_state();
    m_out.delete();
    m_next       = null;
    m_next_state = NEXT_NONE;
    m_pos        = 0;
    m_replaying  = 0;
  endfunction

  virtual function int unsigned n_outstanding();
    return m_out.size();
  endfunction

  virtual function int unsigned n_free();
    return cfg.replay_depth - m_out.size() - (m_next_state != NEXT_NONE);
  endfunction

  virtual function next_state_e next_state();
    return m_next_state;
  endfunction

  // TL Flits whose last part is not acknowledged yet
  virtual function int unsigned n_tl();
    n_tl = (m_next_state == NEXT_READY) ? m_next.n_tl : 0;
    foreach (m_out[i]) n_tl += m_out[i].n_tl;
  endfunction

  virtual function bit [8:0] oldest_seq();
    return m_out[0].seq_no;
  endfunction

  // An entry is reserved already, or can be reserved now
  virtual function bit has_space();
    return m_next_state == NEXT_RESERVED || (m_next_state == NEXT_NONE && m_out.size() < cfg.replay_depth);
  endfunction

  // Returns 0 when the buffer is full or an entry is reserved already.
  virtual function bit reserve();
    if (m_next_state != NEXT_NONE || m_out.size() >= cfg.replay_depth) return 0;
    m_next_state = NEXT_RESERVED;
    return 1;
  endfunction

  virtual function void release_reservation();
    if (m_next_state != NEXT_RESERVED) `uvm_fatal("DL_TXBUF", "no reservation to give back")
    m_next_state = NEXT_NONE;
  endfunction

  virtual function void set_ready(ualink_dl_flit flit, int unsigned n_tl);
    if (m_next_state != NEXT_RESERVED) `uvm_fatal("DL_TXBUF", "payload without a reservation")
    m_next       = ualink_dl_replay_entry::type_id::create("entry");
    m_next.flit  = flit;
    m_next.n_tl  = n_tl;
    m_next_state = NEXT_READY;
  endfunction

  // First transmission of the payload that is ready
  virtual function ualink_dl_replay_entry commit(bit [8:0] seq_no);
    if (m_next_state != NEXT_READY) `uvm_fatal("DL_TXBUF", "no payload is ready")
    m_next.seq_no = seq_no;
    m_out.push_back(m_next);
    commit        = m_next;
    m_next        = null;
    m_next_state  = NEXT_NONE;
    if (m_out.size() > max_outstanding) max_outstanding = m_out.size();
  endfunction

  // Replay from the entry number first (0 = the oldest one) to the newest
  virtual function void start_replay(int unsigned first);
    if (first >= m_out.size()) `uvm_fatal("DL_TXBUF", "replay of an entry that does not exist")
    m_pos       = first;
    m_replaying = 1;
  endfunction

  virtual function int unsigned n_to_replay();
    return m_replaying ? m_out.size() - m_pos : 0;
  endfunction

  virtual function ualink_dl_replay_entry next_replay();
    next_replay = m_out[m_pos];
    m_pos++;
    if (m_pos == m_out.size()) m_replaying = 0;
  endfunction

  // Removes the n oldest entries. A replay goes on with the oldest one that is left and
  // not replayed yet (assumption Q7).
  virtual function void retire(int unsigned n);
    if (n > m_out.size()) `uvm_fatal("DL_TXBUF", "more entries acknowledged than outstanding")
    repeat (n) void'(m_out.pop_front());
    m_pos = (n > m_pos) ? 0 : m_pos - n;
    if (m_pos >= m_out.size()) m_replaying = 0;
  endfunction

endclass: ualink_dl_replay_buffer

`endif // UALINK_DL_REPLAY_BUFFER_SV
