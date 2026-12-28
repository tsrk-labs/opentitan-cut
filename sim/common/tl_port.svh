// Flattened TL-UL host-side ports for cocotb test benches.
// `TL_FLAT_PORTS(pfx) declares the ports, `TL_FLAT_CONNECT(pfx, h2d, d2h)
// packs/unpacks them into tlul_pkg structs.
`define TL_FLAT_PORTS(pfx) \
  input  logic        pfx``a_valid, \
  input  logic [2:0]  pfx``a_opcode, \
  input  logic [2:0]  pfx``a_param, \
  input  logic [1:0]  pfx``a_size, \
  input  logic [7:0]  pfx``a_source, \
  input  logic [31:0] pfx``a_address, \
  input  logic [3:0]  pfx``a_mask, \
  input  logic [31:0] pfx``a_data, \
  input  logic [3:0]  pfx``a_user_instr_type, \
  input  logic [6:0]  pfx``a_user_cmd_intg, \
  input  logic [6:0]  pfx``a_user_data_intg, \
  input  logic        pfx``d_ready, \
  output logic        pfx``a_ready, \
  output logic        pfx``d_valid, \
  output logic [2:0]  pfx``d_opcode, \
  output logic [1:0]  pfx``d_size, \
  output logic [7:0]  pfx``d_source, \
  output logic [31:0] pfx``d_data, \
  output logic        pfx``d_error, \
  output logic [6:0]  pfx``d_user_rsp_intg, \
  output logic [6:0]  pfx``d_user_data_intg

`define TL_FLAT_CONNECT(pfx, h2d, d2h) \
  assign h2d = '{ \
    a_valid: pfx``a_valid, a_opcode: tlul_pkg::tl_a_op_e'(pfx``a_opcode), \
    a_param: pfx``a_param, a_size: pfx``a_size, a_source: pfx``a_source, \
    a_address: pfx``a_address, a_mask: pfx``a_mask, a_data: pfx``a_data, \
    a_user: '{rsvd: '0, instr_type: prim_mubi_pkg::mubi4_t'(pfx``a_user_instr_type), \
              cmd_intg: pfx``a_user_cmd_intg, data_intg: pfx``a_user_data_intg}, \
    d_ready: pfx``d_ready}; \
  assign pfx``a_ready = d2h.a_ready; \
  assign pfx``d_valid = d2h.d_valid; \
  assign pfx``d_opcode = d2h.d_opcode; \
  assign pfx``d_size = d2h.d_size; \
  assign pfx``d_source = d2h.d_source; \
  assign pfx``d_data = d2h.d_data; \
  assign pfx``d_error = d2h.d_error; \
  assign pfx``d_user_rsp_intg = d2h.d_user.rsp_intg; \
  assign pfx``d_user_data_intg = d2h.d_user.data_intg
