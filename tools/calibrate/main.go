// Command calibrate runs a fixed single-threaded integer loop of about one second, so the
// aggregate can compare this runner's speed with the speed of the baseline's runners.
package main

import (
	"flag"
	"fmt"
)

func main() {
	n := flag.Uint64("n", 400_000_000, "iterations")
	flag.Parse()
	fmt.Println(spin(*n))
}

// spin returns a checksum of n dependent xorshift-multiply steps, so the loop cannot be removed.
func spin(n uint64) uint64 {
	x := uint64(0x9e3779b97f4a7c15)
	var acc uint64
	for i := uint64(0); i < n; i++ {
		x ^= x << 13
		x ^= x >> 7
		x ^= x << 17
		acc = acc*0x2545f4914f6cdd1d + x
	}
	return acc
}
