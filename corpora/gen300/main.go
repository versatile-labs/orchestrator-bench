// Command gen300 writes a Go module of many packages whose tests take seeded, skewed durations.
package main

import (
	"flag"
	"fmt"
	"go/format"
	"log"
	"math"
	"math/rand/v2"
	"os"
	"path/filepath"
	"slices"
	"strings"
)

const workSource = `// Package work burns a fixed wall time, half of it on the CPU and half asleep.
package work

import (
	"crypto/sha256"
	"time"
)

// Do spends d: the first half hashing, the second half sleeping.
func Do(d time.Duration) [32]byte {
	sum := sha256.Sum256([]byte(d.String()))
	end := time.Now().Add(d / 2)
	for time.Now().Before(end) {
		sum = sha256.Sum256(sum[:])
	}
	time.Sleep(d / 2)
	return sum
}
`

func main() {
	out := flag.String("out", "gen300", "directory to write the module into")
	count := flag.Int("n", 300, "number of packages")
	seed := flag.Uint64("seed", 1, "seed of the durations and imports")
	mix := flag.String("mix", "skewed", "duration mix: skewed (log-normal, a few heavy packages) or realistic (20ms, 100ms, 1s, 2s)")
	flag.Parse()
	if *mix != "skewed" && *mix != "realistic" {
		log.Fatalf("unknown -mix %q", *mix)
	}
	if err := generate(*out, *count, *seed, *mix); err != nil {
		log.Fatal(err)
	}
}

func generate(out string, count int, seed uint64, mix string) error {
	rng := rand.New(rand.NewPCG(seed, seed^0x9e3779b97f4a7c15))
	if err := write(filepath.Join(out, "go.mod"), []byte("module example.com/gen300\n\ngo 1.27\n")); err != nil {
		return err
	}
	if err := writeGo(filepath.Join(out, "internal", "work", "work.go"), workSource); err != nil {
		return err
	}
	heavyCount := count / 50
	if mix == "realistic" {
		heavyCount = count * 15 / 100
	}
	heavy := map[int]bool{}
	for len(heavy) < heavyCount {
		heavy[rng.IntN(count)] = true
	}
	for i := range count {
		name := fmt.Sprintf("p%03d", i)
		var deps []string
		for range rng.IntN(4) {
			if i == 0 {
				break
			}
			dep := fmt.Sprintf("p%03d", rng.IntN(i))
			if !slices.Contains(deps, dep) {
				deps = append(deps, dep)
			}
		}
		if err := writeGo(filepath.Join(out, name, name+".go"), packageSource(name, i, deps)); err != nil {
			return err
		}
		if i%17 == 16 {
			continue
		}
		if err := writeGo(filepath.Join(out, name, name+"_test.go"), testSource(name, pick(mix, rng, heavy[i]))); err != nil {
			return err
		}
	}
	return nil
}

func pick(mix string, rng *rand.Rand, heavy bool) []int {
	if mix == "realistic" {
		return realistic(rng, heavy)
	}
	return durations(rng, heavy)
}

var (
	steps       = []int{20, 100, 1000, 2000}
	unitWeights = []int{70, 27, 3, 0}
	slowWeights = []int{20, 30, 35, 15}
)

func realistic(rng *rand.Rand, heavy bool) []int {
	weights := unitWeights
	if heavy {
		weights = slowWeights
	}
	ms := make([]int, 2+rng.IntN(9))
	for k := range ms {
		roll := rng.IntN(100)
		for j, w := range weights {
			if roll < w {
				ms[k] = steps[j]
				break
			}
			roll -= w
		}
	}
	return ms
}

func durations(rng *rand.Rand, heavy bool) []int {
	n := 2 + rng.IntN(10)
	ms := make([]int, n)
	for k := range ms {
		v := math.Exp(math.Log(12) + 1.1*rng.NormFloat64())
		if heavy {
			v = 600 + rng.Float64()*2400
		}
		ms[k] = max(1, min(int(v), 3000))
	}
	return ms
}

func packageSource(name string, base int, deps []string) string {
	var b strings.Builder
	fmt.Fprintf(&b, "// Package %s is generated.\npackage %s\n\n", name, name)
	if len(deps) > 0 {
		b.WriteString("import (\n")
		for _, d := range deps {
			fmt.Fprintf(&b, "\t\"example.com/gen300/%s\"\n", d)
		}
		b.WriteString(")\n\n")
	}
	fmt.Fprintf(&b, "// Base is the constant of this package.\nconst Base = %d\n\n", base+1)
	b.WriteString("// Value adds the constants of the imported packages to Base.\nfunc Value() int {\n\treturn Base")
	for _, d := range deps {
		fmt.Fprintf(&b, " + %s.Base", d)
	}
	b.WriteString("\n}\n")
	return b.String()
}

func testSource(name string, ms []int) string {
	var b strings.Builder
	fmt.Fprintf(&b, "package %s\n\nimport (\n\t\"testing\"\n\t\"time\"\n\n\t\"example.com/gen300/internal/work\"\n)\n\n", name)
	for k, d := range ms {
		fmt.Fprintf(&b, "func TestCase%02d(t *testing.T) {\n\twork.Do(%d * time.Millisecond)\n\tif Value() <= 0 {\n\t\tt.Fatal(\"value\")\n\t}\n}\n\n", k, d)
	}
	return b.String()
}

func writeGo(path, src string) error {
	formatted, err := format.Source([]byte(src))
	if err != nil {
		return fmt.Errorf("%s: %w", path, err)
	}
	return write(path, formatted)
}

func write(path string, data []byte) error {
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		return err
	}
	return os.WriteFile(path, data, 0o644)
}
