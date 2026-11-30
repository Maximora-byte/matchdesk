//go:build cgo

package main

/*
#include <stdlib.h>
typedef const char RDConstChar;
*/
import "C"

import (
	"encoding/json"
	"unsafe"
)

var node tailnetNode

//export RDStartTailnet
func RDStartTailnet(stateDir *C.RDConstChar) *C.char {
	return encodeResult(node.start(C.GoString((*C.char)(stateDir))))
}

//export RDTailnetStatus
func RDTailnetStatus() *C.char {
	return encodeResult(node.status())
}

//export RDOpenTailnetBridge
func RDOpenTailnetBridge(peer *C.RDConstChar) *C.char {
	if err := node.open(C.GoString((*C.char)(peer))); err != nil {
		return encodeResult(bridgeResult{Error: err.Error()})
	}
	return encodeResult(bridgeResult{Address: loopback.String()})
}

//export RDCloseTailnetBridge
func RDCloseTailnetBridge() {
	node.closeBridge()
}

//export RDTailnetFree
func RDTailnetFree(ptr *C.char) {
	C.free(unsafe.Pointer(ptr))
}

func encodeResult(result any) *C.char {
	encoded, err := json.Marshal(result)
	if err != nil {
		return C.CString(`{"error":"encode Tailnet result"}`)
	}
	return C.CString(string(encoded))
}
