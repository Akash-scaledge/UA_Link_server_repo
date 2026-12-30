`ifndef UPLI_MEM_WR_RD_TEST_SV
`define UPLI_MEM_WR_RD_TEST_SV

// ----------------------------------------------------------------------------
// [mem-model] upli_mem_wr_rd_test : write, then read back, through B's memory
//   A app originator -> TL-A -> TL-B -> B app completer (memory model)
//   For each pair k (NUM_PAIRS, default 8):
//     even k : full Write of 1..4 beats to a new 256-byte block, then Read it
//     odd  k : partial Write (random byte enables) over the block of k-1,
//              then Read it: unwritten byte lanes must keep the old data
//   Then one Read of a block never written: every byte must be the fill
//   value, and the log entry shows a "-- MEM:" line.
//   Checks: every read byte matches the test's own copy of what was written;
//   B's memory (m_cfg_b.comp_cfg[0].mem) holds the same bytes at the end.
//   PASS = UVM_ERROR : 0.   Options: +NUM_PAIRS=<n>
// ----------------------------------------------------------------------------
class upli_mem_wr_rd_test extends upli_p2p_test;

  `uvm_component_utils(upli_mem_wr_rd_test)

  int unsigned num_pairs = 8;
  bit [63:0]   base_addr = 64'h0000_1000_0000;
  bit [7:0]    exp_mem[bit [63:0]];     // test's own copy of every byte written
  int unsigned n_bytes_checked, n_mismatch;

  function new(string name = "upli_mem_wr_rd_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    void'($value$plusargs("NUM_PAIRS=%d", num_pairs));
    if (num_pairs < 1) num_pairs = 1;
  endfunction

  // next response on A, or null after the timeout
  virtual task get_rsp(output ualink_upli_orignator_transaction r);
    r = null;
    fork begin
      fork
        a_rsp_fifo.get(r);
        #(timeout);
      join_any
      disable fork;
    end join
  endtask

  virtual task do_write(bit [63:0] addr, int unsigned nb, bit partial);
    upli_mem_wr_seq s;
    ualink_upli_orignator_transaction r;
    bit [63:0] a;
    int n = 0;
    s = upli_mem_wr_seq::type_id::create("wr");
    s.addr = addr; s.num_beats = nb; s.partial_be = partial;
    s.hex_data = !$test$plusargs("RAND_DATA");   // [hex-data] DEADBEEF, 00C0FFEE, ...; +RAND_DATA=1: random
    s.start(m_env.upli_env.upli_orignator_agent[0].orig_sequencer);
    foreach (s.req.orig_data[b])
      for (int i = 0; i < 64; i++)
        if (s.req.orig_data_byte_en[b][i]) begin
          a = addr + 64*b + i;
          exp_mem[a] = s.req.orig_data[b][8*i +: 8];
          n++;
        end
    get_rsp(r);
    if (r == null)
      `uvm_error("UPLI_MEM_TEST", $sformatf("No WrRsp for Write Tag=0x%0h within %0t", s.req.req_tag, timeout))
    else if (!r.wr_rsp_vld || r.wr_rsp_tag !== s.req.req_tag || r.wr_rsp_status !== 0)
      `uvm_error("UPLI_MEM_TEST", $sformatf("Expected OKAY WrRsp Tag=0x%0h, got WrRsp=%0b RdRsp=%0b Tag=0x%0h Status=%0d",
                 s.req.req_tag, r.wr_rsp_vld, r.rd_rsp_vld, r.wr_rsp_tag, r.wr_rsp_status))
    `uvm_info("UPLI_MEM_TEST", $sformatf("Write Tag=0x%0h Addr=0x%0h %0d beat(s), %0d byte(s) enabled%s",
              s.req.req_tag, addr, nb, n, partial ? " (partial)" : ""), UVM_LOW)
  endtask

  virtual task do_read(bit [63:0] addr, int unsigned nb);
    upli_mem_rd_seq s;
    ualink_upli_orignator_transaction r;
    ualink_upli_mem_model mem = m_cfg_b.comp_cfg[0].mem;
    bit [7:0]  got, exp;
    bit [63:0] a;
    int bad = 0;
    s = upli_mem_rd_seq::type_id::create("rd");
    s.addr = addr; s.num_beats = nb;
    s.start(m_env.upli_env.upli_orignator_agent[0].orig_sequencer);
    get_rsp(r);
    if (r == null) begin
      `uvm_error("UPLI_MEM_TEST", $sformatf("No RdRsp for Read Tag=0x%0h within %0t", s.req.req_tag, timeout))
      return;
    end
    if (!r.rd_rsp_vld || r.rd_rsp_tag !== s.req.req_tag || r.rd_rsp_status !== 0) begin
      `uvm_error("UPLI_MEM_TEST", $sformatf("Expected OKAY RdRsp Tag=0x%0h, got WrRsp=%0b RdRsp=%0b Tag=0x%0h Status=%0d",
                 s.req.req_tag, r.wr_rsp_vld, r.rd_rsp_vld, r.rd_rsp_tag, r.rd_rsp_status))
      return;
    end
    if (r.rd_rsp_data.size() != nb)
      `uvm_error("UPLI_MEM_TEST", $sformatf("RdRsp Tag=0x%0h has %0d beat(s), expected %0d",
                 r.rd_rsp_tag, r.rd_rsp_data.size(), nb))
    foreach (r.rd_rsp_data[b])
      for (int i = 0; i < 64; i++) begin
        a   = addr + 64*b + i;
        got = r.rd_rsp_data[b][8*i +: 8];
        if (exp_mem.exists(a))      exp = exp_mem[a];
        else if (mem.fill_random)   continue;        // random fill: nothing to compare
        else                        exp = mem.fill_byte;
        n_bytes_checked++;
        if (got !== exp) begin
          n_mismatch++;
          if (bad++ < 8)
            `uvm_error("UPLI_MEM_TEST", $sformatf("Read Tag=0x%0h Addr=0x%0h: got 0x%02h, expected 0x%02h%s",
                       s.req.req_tag, a, got, exp, exp_mem.exists(a) ? "" : " (fill, never written)"))
        end
      end
    `uvm_info("UPLI_MEM_TEST", $sformatf("Read  Tag=0x%0h Addr=0x%0h %0d beat(s): %s", s.req.req_tag, addr,
              r.rd_rsp_data.size(), (bad == 0) ? "data matches" : $sformatf("%0d byte(s) wrong", bad)), UVM_LOW)
  endtask

  virtual task run_phase(uvm_phase phase);
    ualink_upli_mem_model mem;
    bit [63:0] addr, a;
    bit [7:0]  d;
    bit        w;
    int unsigned nb, nb_blk;
    int unsigned peek_bad;

    phase.raise_objection(this);
    wait (m_cfg.upli_vif.upli_resetn === 1'b1);
    mem = m_cfg_b.comp_cfg[0].mem;

    for (int k = 0; k < num_pairs; k++) begin
      if (k % 2 == 0) begin
        addr   = base_addr + 64'h100 * (k / 2);
        nb_blk = $urandom_range(1, 4);
        do_write(addr, nb_blk, 0);
      end else begin
        nb = $urandom_range(1, nb_blk);
        do_write(addr, nb, 1);
      end
      do_read(addr, nb_blk);
    end

    // a block nobody wrote: fill value, and a "-- MEM:" line in upli_acc00B_s0_origTL_compAPP.log
    do_read(base_addr + 64'h100 * num_pairs + 64'h10_0000, 1);

    // peek: B's memory holds exactly what the test wrote
    if (exp_mem.first(a)) do begin
      d = mem.read_byte(a, w);
      if (!w || d !== exp_mem[a]) begin
        if (peek_bad++ < 8)
          `uvm_error("UPLI_MEM_TEST", $sformatf("B memory Addr=0x%0h holds 0x%02h (written=%0b), expected 0x%02h",
                     a, d, w, exp_mem[a]))
      end
    end while (exp_mem.next(a));
    if (mem.num_bytes() != exp_mem.num())
      `uvm_error("UPLI_MEM_TEST", $sformatf("B memory holds %0d byte(s), the test wrote %0d",
                 mem.num_bytes(), exp_mem.num()))

    `uvm_info("UPLI_MEM_TEST", $sformatf("%0d byte(s) read back and checked, %0d wrong; %s",
              n_bytes_checked, n_mismatch, mem.convert2string()), UVM_LOW)
    #100ns;
    phase.drop_objection(this);
  endtask: run_phase

endclass: upli_mem_wr_rd_test

`endif // UPLI_MEM_WR_RD_TEST_SV
