`ifndef UALINK_DL_TB_CW_LINK_SV
`define UALINK_DL_TB_CW_LINK_SV

// ----------------------------------------------------------------------------
// One RS codeword on the link: one DL Flit, or one control flit when flit is null
// ----------------------------------------------------------------------------
class ualink_dl_tb_codeword extends uvm_object;

  int unsigned   index;
  int unsigned   group;        // FEC interleave group
  ualink_dl_flit flit;
  bit            lost;         // the receiver sees nothing
  realtime       due;          // time of delivery

  `uvm_object_utils(ualink_dl_tb_codeword)

  function new(string name = "ualink_dl_tb_codeword");
    super.new(name);
  endfunction

endclass: ualink_dl_tb_codeword

// ----------------------------------------------------------------------------
// Slot information with codewords that the RS keeps for itself
// ----------------------------------------------------------------------------
class ualink_dl_tb_slot_info extends ualink_dl_slot_info;

  int unsigned block_every;    // every n-th slot, 0 = none
  int unsigned block_next;     // the next n slots

  int unsigned n_blocked;

  `uvm_object_utils(ualink_dl_tb_slot_info)

  function new(string name = "ualink_dl_tb_slot_info");
    super.new(name);
  endfunction

  virtual function void next_slot(output bit blocked, output int unsigned group);
    super.next_slot(blocked, group);
    if (block_next > 0) begin
      blocked = 1;
      block_next--;
    end
    else if (block_every > 0 && slot % block_every == 0) blocked = 1;
    if (blocked) n_blocked++;
  endfunction

endclass: ualink_dl_tb_slot_info

// ----------------------------------------------------------------------------
// Codeword link model for Release 2, one direction. It stands in for the RS and the
// line. Every flit time is one codeword: the DL Flit that was sent in it, or a control
// flit when the DL sent none. So a transmitter in DL Idle, or a slot blocked by the RS,
// needs no extra handling.
//
// The model numbers the codewords itself. It does not use the slot counter of the
// transmitter, so it can check the transmitter later.
// ----------------------------------------------------------------------------
class ualink_dl_tb_cw_link extends ualink_dl_tb_link;

  `uvm_component_utils(ualink_dl_tb_cw_link)

  uvm_analysis_port #(ualink_dl_rs_item)     rs_ap;     // control flits, to the receiver
  uvm_analysis_port #(ualink_dl_tb_codeword) cw_ap;     // every codeword, for tests

  int unsigned slot_ps        = 6400;
  int unsigned delay_slots    = 0;       // latency is delay_slots + 1/2 flit time
  int unsigned extra_delay_ps = 0;       // slot_ps/2 delivers exactly on a slot boundary
  int unsigned interleave     = 4;       // codewords per group

  // Codeword indexes and groups to disturb. In a corrupted codeword one bit is wrong.
  bit corrupt_cw[int unsigned];
  bit lose_cw[int unsigned];
  bit corrupt_group[int unsigned];
  bit lose_group[int unsigned];

  // Disturbs the next flits of one kind, whenever they come
  bit [2:0]    corrupt_op;
  int unsigned corrupt_op_next;          // number of flits, 0 = none

  // Random CRC errors, in 1/1000 of the DL Flits
  int unsigned corrupt_rate;

  // Scripted partner: the flits of the connected DL are replaced by script[], and by
  // idle_flit when script[] is empty. See ualink_dl_tb_partner.
  bit            scripted;
  ualink_dl_flit script[$];
  ualink_dl_flit idle_flit;

  int unsigned n_codewords;              // since the last restart
  int unsigned n_ctrl;
  int unsigned n_corrupted;              // since the start of the test
  int unsigned n_requests;               // Replay Requests that the DL sent

  protected int unsigned m_request_group;
  protected bit          m_request_seen;
  protected int unsigned m_payload_count;

  protected ualink_dl_flit        m_sent;        // in the current flit time
  protected ualink_dl_tb_codeword m_line[$];     // on the way
  protected event                 m_restart;
  protected event                 m_new_cw;

  function new(string name = "ualink_dl_tb_cw_link", uvm_component parent = null);
    super.new(name, parent);
    rs_ap = new("rs_ap", this);
    cw_ap = new("cw_ap", this);
  endfunction

  virtual function void restart();
    super.restart();
    m_sent         = null;
    n_codewords    = 0;
    m_request_seen = 0;
    m_line.delete();
    -> m_restart;
  endfunction

  virtual function void write(ualink_dl_flit t);
    if (m_sent != null) `uvm_error("DL_LINK", "two DL Flits in one codeword")
    m_sent = t;
    n_flits++;
  endfunction

  // Number of payload flits on the way
  virtual function int unsigned n_payload();
    n_payload = (m_sent != null && m_sent.is_payload());
    foreach (m_line[i]) if (m_line[i].flit != null && m_line[i].flit.is_payload()) n_payload++;
  endfunction

  // Payload that the connected DL sent into a scripted link does not arrive.
  virtual function bit has_flits();
    if (m_sent != null) return 1;
    foreach (m_line[i]) if (m_line[i].flit != null) return 1;
    return 0;
  endfunction

  virtual task run_phase(uvm_phase phase);
    forever begin
      fork
        collect();
        deliver();
        @(m_restart);
      join_any
      disable fork;
      // collect() may have run once more in the time step of the restart
      n_codewords = 0;
      m_line.delete();
    end
  endtask

  // Takes the content of a codeword in the middle of the flit time.
  protected virtual task collect();
    #(slot_ps/2 * 1ps);
    forever begin
      build_codeword();
      -> m_new_cw;
      #(slot_ps * 1ps);
    end
  endtask

  protected virtual function void build_codeword();
    ualink_dl_tb_codeword cw = ualink_dl_tb_codeword::type_id::create("cw");
    cw.index = n_codewords;
    cw.group = cw.index / interleave;
    cw.due   = $realtime + (delay_slots * slot_ps + extra_delay_ps) * 1ps;
    cw.lost  = lose_cw.exists(cw.index) || lose_group.exists(cw.group);
    n_codewords++;
    if (m_sent != null) check_request(cw.group);
    if (scripted) m_sent = (script.size() > 0) ? script.pop_front() : idle_flit;
    if (m_sent == null) n_ctrl++;
    else begin
      if (!$cast(cw.flit, m_sent.clone())) `uvm_fatal("DL_LINK", "clone failed")
      if (is_disturbed(cw)) begin
        cw.flit.raw[$urandom_range(UALINK_DL_FLIT_BYTES - 1, 0)] ^= 8'(1 << $urandom_range(7, 0));
        n_corrupted++;
      end
      m_sent = null;
    end
    m_line.push_back(cw);
    cw_ap.write(cw);
  endfunction

  protected virtual function bit is_disturbed(ualink_dl_tb_codeword cw);
    if (corrupt_op_next > 0 && cw.flit.raw[626][7:5] == corrupt_op) begin
      corrupt_op_next--;
      return 1;
    end
    if (corrupt_rate > 0 && $urandom_range(999, 0) < corrupt_rate) return 1;
    if (cw.flit.is_payload()) begin
      m_payload_count++;
      if (m_payload_count == corrupt_nth) return 1;       // from ualink_dl_tb_link, counts payload flits here
    end
    return corrupt_cw.exists(cw.index) || corrupt_group.exists(cw.group);
  endfunction

  // At most one Replay Request in each codeword group (spec 6.6.1, 6.6.6.7)
  protected virtual function void check_request(int unsigned group);
    if (m_sent.raw[626][7:5] != 3'b011) return;
    if (m_request_seen && m_request_group == group)
      `uvm_error("DL_LINK", $sformatf("two Replay Requests in codeword group %0d", group))
    m_request_seen  = 1;
    m_request_group = group;
    n_requests++;
  endfunction

  // The n DL Flits from the one that is sent after offset more flit times
  virtual function void corrupt_next(int unsigned n = 1, int unsigned offset = 0);
    for (int unsigned i = 0; i < n; i++) corrupt_cw[n_codewords + offset + i] = 1;
  endfunction

  virtual function void lose_next(int unsigned n = 1, int unsigned offset = 0);
    for (int unsigned i = 0; i < n; i++) lose_cw[n_codewords + offset + i] = 1;
  endfunction

  protected virtual task deliver();
    ualink_dl_tb_codeword cw;
    ualink_dl_rs_item     rs;
    forever begin
      while (m_line.size() == 0) @(m_new_cw);
      if (m_line[0].due > $realtime) #(m_line[0].due - $realtime);
      if (m_line.size() == 0) continue;     // restart() in between
      cw = m_line.pop_front();
      if (cw.lost) continue;
      if (cw.flit != null) out_ap.write(cw.flit);
      else begin
        rs      = ualink_dl_rs_item::type_id::create("rs");
        rs.kind = UALINK_DL_RS_CTRL_FLIT;
        rs_ap.write(rs);
      end
    end
  endtask

endclass: ualink_dl_tb_cw_link

`endif // UALINK_DL_TB_CW_LINK_SV
