// Run from the workspace root. Receipt keys must cover everything a test reads.
// Blood manifests here use literal member paths, package names and Dep records.
import { readFileSync } from "node:fs"
import { strict as assert } from "node:assert"

const read = (file: string) => readFileSync(file, "utf8")
const workspace = read("workspace.blood").match(/members\s*:\s*\[([^\]]*)\]/)
assert(workspace, "missing workspace members")
const members = [...workspace[1].matchAll(/"([^"]+)"/g)].map(m => m[1])
assert(members.length, "empty workspace")
const names = new Map<string, string>()
const manifests = new Map<string, string>()
for (const dir of members) {
    const source = read(dir + "/package.blood")
    const name = source.match(/\bPackage\s*\{\s*name\s*:\s*"([^"]+)"/)?.[1]
    assert(name && !names.has(name), dir + " has missing or duplicate name")
    names.set(name, dir)
    manifests.set(dir, source)
}

function dependencies(dir: string) {
    const src = manifests.get(dir)
    assert(src, "unknown test target " + dir)
    const deps = [...src.matchAll(/\bDep\s*\{\s*name\s*:\s*"([^"]+)"/g)]
    assert.equal(deps.length, (src.match(/\bDep\b/g) ?? []).length, "unrecognized dependency in " + dir)
    return deps.map(m => names.get(m[1])).filter((p): p is string => !!p)
}

function requiredInputs(targets: string[]) {
    const dirs = new Set(targets)
    for (const dir of dirs) {
        for (const dep of dependencies(dir)) dirs.add(dep)
    }
    const inputs = ["workspace.blood", "package.lock", "blood-toolchain.toml"]
    for (const dir of dirs) inputs.push(dir + "/")
    // The CLI grant parity test reads manifests outside its import graph.
    if (targets.includes("packages/cli")) {
        const test = read("packages/cli/src/scaffold_git_tests.blood")
        const list = test.match(/let dirs\s*=\s*\[([^\]]+)\]/)
        assert(list, "review CLI grant parity test inputs")
        const paths = [...list[1].matchAll(/"([^"]+)"/g)]
        assert(paths.length, "missing CLI manifest paths")
        for (const [, name] of paths) {
            const dir = "packages/" + name
            assert(manifests.has(dir), "missing manifest for " + name)
            if (!dirs.has(dir)) inputs.push(dir + "/package.blood")
        }
    }
    return inputs
}

type Lane = { id: string, cmd: string, inputs: string[], min_tests: number }
const config = JSON.parse(read("clot.json"))
const policy = config.queue_policies.find((p: { branch: string }) => p.branch === "main")
const lanes: Lane[] = config.steps.filter((s: Lane) => s.id.startsWith("test-"))
const covered: string[] = []
let floor = 0
for (const lane of lanes) {
    assert(policy.required.includes(lane.id), "optional test lane " + lane.id)
    const cmd = lane.cmd.replace(/^BLOOD_NO_VERDICT_CACHE=1 /, "")
    assert(cmd.startsWith("blood test "), "unknown test command " + lane.id)
    const targets = cmd.split(/\s+/).slice(2)
    if (targets.includes("packages/cli")) {
        assert(lane.cmd !== cmd, "CLI reads manifests outside the fleet cache scope")
    }
    for (const input of requiredInputs(targets)) {
        assert(lane.inputs.includes(input), lane.id + " missing receipt input " + input)
    }
    covered.push(...targets)
    assert(Number.isInteger(lane.min_tests) && lane.min_tests > 0, "missing floor " + lane.id)
    floor += lane.min_tests
}
assert.deepEqual(covered.sort(), members.sort(), "each workspace member must be tested once")
assert(floor >= 505 && policy.min_tests === floor, "inconsistent main test floor")
console.log("Test inputs OK", members.length, "members,", floor, "tests required")
