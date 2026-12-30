//------------------------------------------------------------------------------
// TL TX FLIT Transactor
//   put(packet) -> request or response queue -> codecs -> 64-byte FLITs -> flit_ap
//
//   Once per clock (when the FLITs of the last packet are out) it sends the first
//   of these that can go:
//     1. what flow control wants to send: initial credits, credit returns
//     2. the oldest response or the oldest request that has its TL credits; if
//        both can go they take turns
//   Requests and responses have separate queues, so a request that waits for a
//   credit never blocks a response (that could deadlock two TLs).
//   All FLITs of a packet are published together, so packets never interleave.
//------------------------------------------------------------------------------
`ifndef UALINK_TL_TX_FLIT_TRANSACTOR_SV 
`define UALINK_TL_TX_FLIT_TRANSACTOR_SV
 
 class ualink_tl_tx_flit_transactor extends uvm_component;

  `uvm_component_utils(ualink_tl_tx_flit_transactor)
  `uvm_register_cb(ualink_tl_tx_flit_transactor, ualink_tl_callback)

  // Outgoing packed TL flits
  uvm_analysis_port #(ualink_tl_transaction) flit_ap;

  // Set by ualink_tl_core. Without vif only the packing functions can be used.
  ualink_tl_config              cfg;
  ualink_tl_credit_mgr          crd;
  virtual ualink_upli_interface vif;

  protected ualink_tl_packet req_q[$], rsp_q[$];
  protected int unsigned     busy;            // clocks until the last packet's FLITs are out
  protected bit              req_was_last;

  // statistics
  int unsigned n_req, n_rsp, n_pkt_flits;

   function new(string name = "ualink_tl_tx_flit_transactor", uvm_component parent = null);
    super.new(name, parent);
    flit_ap   = new("flit_ap",   this);
  endfunction

  // hand over one request or response; it is sent when its turn and credits come
  virtual function void put(ualink_tl_packet p);
    bit drop;
    `uvm_do_callbacks(ualink_tl_tx_flit_transactor, ualink_tl_callback, pre_send_packet(this, p, drop))
    if (drop) return;
    if (p.is_rsp()) rsp_q.push_back(p);
    else            req_q.push_back(p);
  endfunction

  virtual function int unsigned num_waiting();
    return req_q.size() + rsp_q.size();
  endfunction

  virtual function void reset();
    req_q.delete();
    rsp_q.delete();
    busy         = 0;
    req_was_last = 0;
  endfunction

  //----------------------------------------------------------------------------
  // Run phase:
  //----------------------------------------------------------------------------
  task run_phase(uvm_phase phase);
    virtual ualink_upli_orignator_interface clk_vif;
    if (vif == null) return;     // packing functions only (unit test)
    clk_vif = vif.get_orignator_if(0);
    forever begin
      @(clk_vif.upli_orignator_mon_cb);   // same clocking event as the UPLI agents
      if (vif.upli_resetn === 1'b1) one_clock();
    end
  endtask

  protected virtual function void one_clock();
    logic [255:0] lower;
    bit           lower_is_msg;
    if (cfg.fc_enable) crd.tick();
    if (busy > 0) busy--;
    if (busy > 0) return;
    if (cfg.fc_enable && crd.next_flit(lower, lower_is_msg)) begin
      publish_flit({256'b0, lower}, {1'b0, lower_is_msg});   // upper half: NOP
      busy = 1;
      return;
    end
    if (req_was_last) begin
      if (!try_send(rsp_q)) void'(try_send(req_q));
    end
    else begin
      if (!try_send(req_q)) void'(try_send(rsp_q));
    end
  endfunction

  protected virtual function bit try_send(ref ualink_tl_packet q[$]);
    ualink_tl_packet p;
    if (q.size() == 0) return 0;
    p = q[0];
    if (!cfg.fc_enable)    p.set_pool(1);
    else if (!crd.take(p)) return 0;
    void'(q.pop_front());
    req_was_last = !p.is_rsp();
    `uvm_do_callbacks(ualink_tl_tx_flit_transactor, ualink_tl_callback, pre_encode(this, p))
    busy = publish_packet(p);
    `uvm_do_callbacks(ualink_tl_tx_flit_transactor, ualink_tl_callback, post_send_packet(this, p, busy))
    return 1;
  endfunction

  // Codecs + packer. Returns the number of FLITs published.
  virtual function int unsigned publish_packet(ualink_tl_packet p);
    logic [127:0]  field;
    logic [255:0]  control_half;
    tl_half_flit_t halves[], marks[];
    bit            is_msg[];
    logic [511:0]  flits[], mflits[];
    field = p.is_rsp() ? {64'b0, ualink_tl_control_codec::encode_rsp(p.rsp)}
                       : ualink_tl_control_codec::encode_req(p.req);
    ualink_tl_data_codec::split(p, halves, is_msg);
    if (!place_control_field(field, p.is_rsp() ? 2 : 4, control_half)) return 0;
    pack_control_and_data_halves(control_half, halves, flits);
    // The message indicators take the same path as the halves they belong to.
    marks = new[is_msg.size()];
    foreach (marks[i]) marks[i] = is_msg[i];
    pack_control_and_data_halves('0, marks, mflits);
    foreach (flits[i]) publish_flit(flits[i], {mflits[i][256], mflits[i][0]});
    if (p.is_rsp()) n_rsp++;
    else            n_req++;
    n_pkt_flits += flits.size();
    `uvm_info("TL_TX", $sformatf("%s in %0d FLIT(s)", p.convert2string(), flits.size()), UVM_MEDIUM)
    return flits.size();
  endfunction

  protected function void publish_flit(logic [511:0] bits, bit [1:0] msg_ind);
    bit drop;
    ualink_tl_transaction t = ualink_tl_transaction::type_id::create("flit");
    t.data_64B    = new[1];
    t.data_64B[0] = bits;
    t.msg_ind     = msg_ind;
    `uvm_do_callbacks(ualink_tl_tx_flit_transactor, ualink_tl_callback, pre_send_flit(this, t, drop))
    if (!drop) flit_ap.write(t);
  endfunction

  // ---------------------------------------------------------------------------
  // TX packing API (UALink 200 Rev 1.0, Sec. 5.1.1 / Table 5-2).
  // Codec contract: one encoded uncompressed request (128 bits) or response
  // (64 bits, right-justified), and ordered 256-bit data halves. The data
  // codec supplies every implied half, including the byte-enable half for
  // a regular Write. No authentication, messages or coalescing here.
  // An unused control sector is the all-zero NOP (Sec. 5.9.6).
  // ---------------------------------------------------------------------------
  function bit place_control_field(
      input logic [127:0] encoded_field,
      input int unsigned field_sectors,
      output logic [255:0] control_half);
    control_half = '0;
    case (field_sectors)
      4: control_half[255:128] = encoded_field;       // sectors 7:4
      2: control_half[255:192] = encoded_field[63:0];  // sectors 7:6
      default: begin
        `uvm_error("TL_TX_PACK", "Expected a 4-sector request or 2-sector response")
        return 0;
      end
    endcase
    return 1;
  endfunction

  // Place control in the lower half of the first flit. The first data half
  // goes in the upper half. Subsequent data halves proceed in order. If only
  // one half remains, swap it into the upper half, leaving a NOP control
  // half below it. A control-only transaction has a mandatory upper NOP.
  function void pack_control_and_data_halves(
      input logic [255:0] control_half,
      input logic [255:0] data_halves[],
      output logic [511:0] flits[]);
    int unsigned n;
    int unsigned data_index;
    n = data_halves.size();
    flits = new[(n + 2) / 2];
    flits[0] = '0;
    flits[0][255:0] = control_half;
    if (n != 0)
      flits[0][511:256] = data_halves[0];

    data_index = 1;
    for (int i = 1; i < flits.size(); i++) begin
      flits[i] = '0;
      if ((n - data_index) == 1) begin
        flits[i][511:256] = data_halves[data_index];
        data_index++;
      end
      else begin
        flits[i][255:0]   = data_halves[data_index];
        flits[i][511:256] = data_halves[data_index + 1];
        data_index += 2;
      end
    end
  endfunction

  // One fresh transaction (and allocated single-element array) per flit.
  // The receiver consumes data_64B[0] on each published object.
  function void publish_packed_flits(input logic [511:0] flits[]);
    ualink_tl_transaction out;
    foreach (flits[i]) begin
      out = ualink_tl_transaction::type_id::create($sformatf("flit_%0d", i));
      out.data_64B = new[1];
      out.data_64B[0] = flits[i];
      flit_ap.write(out);
    end
  endfunction

  // Independent entry point for mock codecs today and the real codecs
  // following the shared interface review. No legacy field/payload builders.
  function bit publish_encoded_transaction(
      input logic [127:0] encoded_field,
      input int unsigned field_sectors,
      input logic [255:0] data_halves[]);
    logic [255:0] control_half;
    logic [511:0] flits[];
    if (!place_control_field(encoded_field, field_sectors, control_half))
      return 0;
    pack_control_and_data_halves(control_half, data_halves, flits);
    publish_packed_flits(flits);
    return 1;
  endfunction

  virtual function void report_phase(uvm_phase phase);
    super.report_phase(phase);
    if (vif == null) return;
    `uvm_info("TL_TX", $sformatf("sent %0d request(s) and %0d response(s) in %0d FLIT(s); %0d packet(s) still waiting",
              n_req, n_rsp, n_pkt_flits, num_waiting()), UVM_LOW)
  endfunction

endclass 

typedef uvm_callbacks #(ualink_tl_tx_flit_transactor, ualink_tl_callback) ualink_tl_tx_cbs;

// Local TX-only UVM test. No shared package or Makefile changes required.
`include "ualink_tl_tx_pack_test.sv"
`endif // UALINK_TL_TX_FLIT_TRANSACTOR_SV
