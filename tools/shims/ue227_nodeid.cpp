// LD_PRELOAD shim for OldUnreal 227's ucc on Linux: a fixed UUID node identifier.
//
// 227's Core.so creates a GUID for every package it saves (appCreateGuid -> uuid_create -> get_ieee_node_identifier), and
// get_ieee_node_identifier derives the 6-byte node from appGetLocalIP(). On this machine that crashed now and then (SIGSEGV in
// appGetGUID while `ucc make` saved a package), so scripts/setup-runtime.sh preloads this while it builds its test
// packages. get_ieee_node_identifier is exported and called through the PLT, so this definition takes its place; the node only
// distinguishes machines in the GUID (the time and a random part still vary).
//   g++ -shared -fPIC -O2 tools/shims/ue227_nodeid.cpp -o build/tools/ue227_nodeid.so
extern "C++" void get_ieee_node_identifier(unsigned char* node)
{
	static const unsigned char fixed[6] = { 0x02, 0x4e, 0x41, 0x42, 0x32, 0x27 };     // locally administered address
	for (int i = 0; i < 6; i++) node[i] = fixed[i];
}
