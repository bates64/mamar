import { MusicSamples } from "pm64-typegen"

import { encodeToSave } from "./recordings"
import { envelopesOf } from "./soundBank"

import { ensureBridge } from "../bridge"
import { sampleReach } from "../doc/pitchLimit"
import { decode } from "../store/root"

/**
 * Which soundfont a MIDI file was made for, which says how to read its programs and drum notes: General MIDI, as most
 * are, or Paper Mario's, whose instruments are the game's own samples.
 */
export type MidiMapping = "GeneralMidi" | "PaperMario"

const musicSamplesCache = new WeakMap<ArrayBuffer, MusicSamples>()

/** What sound bank `sbn` says about the samples of its music banks, for choosing how a MIDI file's parts play. */
export function musicSamples(sbn: ArrayBuffer): MusicSamples {
    let samples = musicSamplesCache.get(sbn)
    if (!samples) {
        const envelopes = (number: number) =>
            envelopesOf(sbn, { bank_set: "Music", bank: number >> 4, instrument: number & 0xF, envelope: 0 })
        samples = {
            reach: sampleReach(sbn),
            releases: Array.from({ length: 256 }, (_, number) => envelopes(number)?.map(({ release }) => release) ?? []),
        }
        musicSamplesCache.set(sbn, samples)
    }
    return samples
}

/**
 * Makes a song from MIDI file `data`, named `name`, reading its programs and drum notes as `mapping` says, and encodes
 * it to save, playing the instruments of sound bank `sbn`. The song can be reimported from the file.
 */
export async function importMidi(data: Uint8Array, name: string, mapping: MidiMapping, sbn: ArrayBuffer): Promise<Uint8Array> {
    await ensureBridge()
    const { bgm, importBase } = decode(data, sbn, name, mapping, musicSamples(sbn))
    return encodeToSave(bgm, importBase, sbn)
}
