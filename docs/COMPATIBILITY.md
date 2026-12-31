# Which PCs the kit has been tried on

> **W11Kit** · [Home](../README.md) · [Guide](GUIDE.md) · [Profiles](reference/PROFILES.md)
> A word you don't know? [Glossary](GLOSSARY.md)

One line per PC model or profile, with what was really done. A model that isn't here hasn't been
tried: it may well work, but nobody has reported it. The kit refuses a PC that can't run
Windows 11 ([what it checks](TROUBLESHOOTING.md#windows-11s-hardware-requirements)).

| PC | Processor and graphics | Profile | VM test | Real install | Kit version | Reported by |
|---|---|---|---|---|---|---|
| Lenovo Legion T5 30AGB10 (90YJ), desktop | AMD Ryzen 7 7800X3D, NVIDIA GeForce RTX 5070 | [`legion-t5`](../profiles/legion-t5/README.md) | Pass | Yes | 0.2.0-beta | The maintainer |
| Any other PC, without a profile of its own | - | `generic` | Pass | No report yet | 0.2.0-beta | The maintainer |

- **VM test**: the ISO built with that profile installed itself in a Hyper-V virtual machine and
  ended in `RESULT: PASS`. That proves the image, not the model's devices: a virtual machine has
  none of them ([what the test covers](dev/TESTING.md#the-hyper-v-vm-test)).
- **Real install**: somebody installed the ISO on that model and sent the validator's report.
- **Kit version**: the newest release the VM test passed for. The real install may be older.

**Not tried yet:** Intel processors, Intel or AMD graphics, laptops, and PCs with Wi-Fi only.

## Add your PC

Installed the kit on another model? Whether it worked or not, your report helps the next person:

1. Make a profile on that PC and test it
   ([contributing a hardware profile](../.github/CONTRIBUTING.md#contributing-a-hardware-profile)).
2. Send the validator's report (`W11Kit-Validation.md`) **without personal data**: no computer
   name, account names, MAC addresses or serial numbers.
3. The line in this table comes in the same pull request. *Reported by* is the name you choose,
   or *a user*.
