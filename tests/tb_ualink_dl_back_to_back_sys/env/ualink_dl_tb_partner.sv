`ifndef UALINK_DL_TB_PARTNER_SV
`define UALINK_DL_TB_PARTNER_SV

// ----------------------------------------------------------------------------
// Scripted partner: takes the place of the transmitter of one DL, so that the other
// DL gets flits that a test writes by hand. The replaced DL still receives.
//
// The header bits are put together here from Tables 6-14 and 6-15, without the header
// types of the DL package.
// ----------------------------------------------------------------------------
class ualink_dl_tb_partner extends uvm_object;

  ualink_dl_tb_cw_link link;

  `uvm_object_utils(ualink_dl_tb_partner)

  function new(string name = "ualink_dl_tb_partner");
    super.new(name);
  endfunction

  // From now on the link carries NOP Flits with this Ack, and what send() adds.
  virtual function void start(ualink_dl_tb_cw_link l, int last_seq = 511, int ack = 511);
    link          = l;
    link.scripted = 1;
    set_idle(last_seq, ack);
  endfunction

  virtual function void set_idle(int last_seq, int ack);
    link.idle_flit = command(3'b010, 0, ack, last_seq);
  endfunction

  virtual function void stop();
    link.scripted = 0;
  endfunction

  virtual function void send(ualink_dl_flit f);
    link.script.push_back(f);
  endfunction

  virtual function ualink_dl_flit explicit_flit(bit payload, int seq, bit [2:0] op = 3'b000);
    return build({op, payload, 3'b000, 9'(seq), 8'h00}, payload);
  endfunction

  virtual function ualink_dl_flit command(bit [2:0] op, bit payload, int ack_req_seq, int seq);
    return build({op, payload, 9'(ack_req_seq), 3'(seq), 8'h00}, payload);
  endfunction

  // A payload flit carries one random TL Flit in the first sectors of segment 0.
  protected virtual function ualink_dl_flit build(bit [23:0] fh, bit payload);
    ualink_dl_flit f = ualink_dl_flit::type_id::create("scripted");
    if (payload) begin
      for (int k = 0; k < 16; k++) f.set_sector(k, $urandom());
      f.raw[67] = 8'h10;                       // TL Flit[0] present, no message
    end
    {f.raw[626], f.raw[625], f.raw[624]} = fh;
    f.set_crc(f.calc_crc());
    return f;
  endfunction

  // The TL Flit of a payload flit made by build()
  virtual function ualink_dl_tl_flit tl_of(ualink_dl_flit f);
    tl_of = ualink_dl_tl_flit::type_id::create("tl");
    for (int k = 0; k < 16; k++) tl_of.data[32*k +: 32] = f.get_sector(k);
  endfunction

endclass: ualink_dl_tb_partner

`endif // UALINK_DL_TB_PARTNER_SV
