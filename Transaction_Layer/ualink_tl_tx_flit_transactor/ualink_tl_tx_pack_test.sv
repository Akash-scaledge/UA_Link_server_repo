`ifndef UALINK_TL_TX_PACK_TEST_SV
`define UALINK_TL_TX_PACK_TEST_SV

// Directed, isolated TX packing test. The fields and data halves below are
// synthetic codec outputs; this test does not claim UPLI codec compliance.
class ualink_tl_tx_pack_test extends uvm_test;
  `uvm_component_utils(ualink_tl_tx_pack_test)

  ualink_tl_tx_flit_transactor tx;
  uvm_tlm_analysis_fifo #(ualink_tl_transaction) sink;

  function new(string name = "ualink_tl_tx_pack_test",
               uvm_component parent = null);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    tx = ualink_tl_tx_flit_transactor::type_id::create("tx", this);
    sink = new("sink", this);
  endfunction

  function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    tx.flit_ap.connect(sink.analysis_export);
  endfunction

  function bit check_case(
      input string case_name,
      input logic [127:0] field_bits,
      input int unsigned field_sectors,
      input logic [255:0] data_halves[],
      input logic [511:0] expected[]);
    ualink_tl_transaction got;
    ualink_tl_transaction previous;
    bit ok;
    ok = 1;
    previous = null;

    if (!tx.publish_encoded_transaction(field_bits, field_sectors, data_halves)) begin
      `uvm_error("TL_TX_PACK_TEST", $sformatf("%s: publish rejected", case_name))
      return 0;
    end
    foreach (expected[i]) begin
      if (!sink.try_get(got)) begin
        `uvm_error("TL_TX_PACK_TEST", $sformatf("%s: missing flit %0d", case_name, i))
        ok = 0;
        break;
      end
      if (got == null) begin
        `uvm_error("TL_TX_PACK_TEST", $sformatf("%s: null object at %0d", case_name, i))
        ok = 0;
        continue;
      end
      if (got == previous) begin
        `uvm_error("TL_TX_PACK_TEST", $sformatf("%s: reused object at %0d", case_name, i))
        ok = 0;
      end
      previous = got;
      if (got.data_64B.size() != 1) begin
        `uvm_error("TL_TX_PACK_TEST", $sformatf("%s: bad payload array size at %0d", case_name, i))
        ok = 0;
      end
      else if (got.data_64B[0] !== expected[i]) begin
        `uvm_error("TL_TX_PACK_TEST",
          $sformatf("%s: flit %0d expected=%0128h got=%0128h",
                    case_name, i, expected[i], got.data_64B[0]))
        ok = 0;
      end
    end
    if (sink.used() != 0) begin
      `uvm_error("TL_TX_PACK_TEST", $sformatf("%s: extra flits=%0d", case_name, sink.used()))
      ok = 0;
      while (sink.try_get(got)) begin end
    end
    if (ok)
      `uvm_info("TL_TX_PACK_TEST", $sformatf("%s PASS (%0d flits)", case_name, expected.size()), UVM_LOW)
    return ok;
  endfunction

  task run_phase(uvm_phase phase);
    logic [127:0] mock_wr, mock_rd;
    logic [63:0] mock_wr_rsp, mock_rd_rsp;
    logic [255:0] d0, d1, be_half;
    logic [255:0] halves[];
    logic [511:0] expected[];
    int unsigned passed;

    phase.raise_objection(this);
    passed = 0;
    // Mock outputs have the appropriate field-width and distinct bit
    // patterns. The real control/data codecs are independently owned.
    mock_wr     = 128'h1a0123456789abcdef0123456789abcd;
    mock_rd     = 128'h103fedcba9876543210fedcba9876543;
    mock_wr_rsp = 64'h210123456789abcd;
    mock_rd_rsp = 64'h200fedcba9876543;
    d0          = {8{32'hA1B2C3D4}};
    d1          = {8{32'h5E6F7081}};
    be_half     = {192'b0, 64'hFFFFFFFFFFFFFFFF};

    // Write request: [control,D0], [D1,BE].
    halves = new[3];
    halves[0] = d0;
    halves[1] = d1;
    halves[2] = be_half;
    expected = new[2];
    expected[0] = {d0, mock_wr, 128'b0};
    expected[1] = {be_half, d1};
    if (check_case("write_request", mock_wr, 4, halves, expected)) passed++;

    // Write response: [control, mandatory NOP].
    halves = new[0];
    expected = new[1];
    expected[0] = {256'b0, mock_wr_rsp, 192'b0};
    if (check_case("write_response", {64'b0,mock_wr_rsp}, 2, halves, expected)) passed++;

    // Read request: [control, mandatory NOP].
    expected[0] = {256'b0, mock_rd, 128'b0};
    if (check_case("read_request", mock_rd, 4, halves, expected)) passed++;

    // Read response: [control,D0], [NOP control,swapped D1].
    halves = new[2];
    halves[0] = d0;
    halves[1] = d1;
    expected = new[2];
    expected[0] = {d0, mock_rd_rsp, 192'b0};
    expected[1] = {d1, 256'b0};
    if (check_case("read_response", {64'b0,mock_rd_rsp}, 2, halves, expected)) passed++;

    if (passed == 4)
      `uvm_info("TL_TX_PACK_TEST", "ALL 4 TX PACKING CHECKS PASSED", UVM_NONE)
    else
      `uvm_error("TL_TX_PACK_TEST", $sformatf("Only %0d/4 cases passed", passed))
    phase.drop_objection(this);
  endtask
endclass

`endif // UALINK_TL_TX_PACK_TEST_SV
