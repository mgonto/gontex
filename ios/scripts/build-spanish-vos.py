#!/usr/bin/env python3
"""Builds Spanish with vos (Labs): HEXKeyboard/TypingModel/es-vos.hextm and es-vos.valid, the
Spanish typing model (es.hextm, build-typing-model.py) with the words of Argentina's and
Uruguay's Spanish it lacks. The words es.hextm has keep their costs; the model is the same
format and the same size, so the pairs that tell the least make room for the new words.

What joins, each word counted in the same Google Books Ngram v3 Spanish counts (1980-2019):

- Vos's own verb forms, made by rule from every verb RLA-ES's es_ES Hunspell dictionary
  conjugates (the entries flagged R, I or X) whose infinitive es.hextm has: the present
  ("tenés", "querés", "hablás"), the imperative ("mirá", "tené", "vení") and the imperative
  with one or two pronouns after it ("decime", "fijate", "sentate", "contámelo"). Vos is
  regular where tú is not, so the rule is the whole of it; ser, ir, dar and ver have none of
  their own ("sos" is in es.hextm). A form is a word when the books have it MIN_COUNT times.
- The words RLA-ES's es_AR dictionary accepts and its es_ES and es_MX ones refuse ("laburo",
  "quilombo", "pucho"), as common in the books as es.hextm's rarest word, as es.hextm takes
  the other two lists' words; REGIONAL_LETTERS letters or more, since a rare short word is
  what a slip of a common one spells, and none that ends as a vos form does.
- CHAT_WORDS, es-vos-chat-words.tsv beside this script: everyday words neither list has, or
  has too rarely for that rule ("pibe", "bondi", "chau", "jaja", "porfa", "peli", "chabón"),
  each a word when the books have it MIN_COUNT times, at the cost the books give it. The
  file gives some a tier, build-typing-model.py's TIER_COST (or a cost in nats, "11.5"), and
  so it may any word another
  rule here finds or es.hextm has ("pasame", "laburo", "boludo", "hola"): a tier is the
  word's cost whatever the books say and whatever the rule made of them, since a chat is
  what books have least of ("chau" 47,991 times, "hola" 789,485, "bancame" 54).
- REGIONAL_VERBS: everyday verbs es_ES.dic lacks ("laburar", "bancar", "boludear"), so the
  rule above never reaches them. Each takes every form RLA-ES's rules for a regular verb make
  of it (es_AR.aff's flags R, E and D, as es_AR.dic has "boludear/RED": "laburando",
  "laburé", "bancá", "bancás"), its infinitive with a pronoun ("bancarme") and vos's
  imperative with pronouns ("bancate", "bancame", "bancátela"), a word when the books have
  it MIN_COUNT times. The books that have these verbs are written with vos ("laburás" 347
  times and "laburas" never, "bancate" 171 and "báncate" never), so a form costs what the
  books give it, without BOOST, and never less than its infinitive: one the books have more
  often is something else too ("banque" is French's 26,566 times, "bancar" has 5,807).

Books are written with tú: they have a vos form about 25 times less often than the tú form
it stands for ("sabés" 145,518 times, "sabes" 3,399,180; "dejame" 20,574, "déjame" 453,096).
Someone who writes with vos uses one as often as the other, so a vos form counts BOOST nats
commoner than the books have it, and never commoner than:
- the present: its tú form ("sabes"; "tienes" for "tenés": the stem's last vowel may be
  tú's diphthong) and its infinitive less OVER_INFINITIVE;
- the imperative: its infinitive less OVER_INFINITIVE (tú's is also "él mira", so it says
  nothing);
- with pronouns: its tú form ("déjame", "cuéntame", "dime"), which must be TWIN_RATIO times
  commoner in the books than the form itself; or, where tú's is rare ("andate": tú says
  "vete"), the verb's accented vos forms ("andá", "andás") must be EVIDENCE_RATIO times as
  common as it, and the limit is its infinitive. A token that passes neither is something
  else the rule happens to spell ("private", "presupuestales", "Alzate") and is left out.
  So is one two of es.hextm's words spell when a space is missed, where es.hextm keeps
  their pair and the two cost JOINED nats or less together ("parala": "para la"), and one
  that is a word of es.hextm's without its accent where es_ES.dic has that word as one
  with a plural, a noun and not tú's form ("petalos" is "pétalos", "bufalo" "búfalo").
An -ir verb's present is vosotros's too ("vivís", "salís"), which the books write little more
than vos: one es.hextm has is raised like any other present, or "venís" would lose its swipe to
"venía" and "vienes". "seguís" has a tier besides, or "seis", 3.5 nats commoner and across the
same keys, keeps its swipe. One it lacks ("subís", "elegís") is left out, and its imperative, yo's past
too ("salí", "viví"), keeps es.hextm's count.
VOS_TWINS' words, which es.hextm has, are raised the same way ("vos" to "tú", "sos" to "eres"),
and VOS_IN_BASE's, the vos forms it has, like the new ones.

A word rarer than es.hextm's rarest stays out of the model: a word, but not one a slip is
read as. es-vos.valid lists every word found, in the model or not (one per line, sorted by
UTF-8 bytes): what Spanish with vos adds to the words the iPhone's dictionary knows.

A pair's cost is P(second | first) as the books have it. A pair after a vos form is weighed
as often as the form now counts, so "tenés que" is kept like "tienes que". A tier is no
count of the books', so what follows its word stays as many times as the books have it and
tells less (they say little of what a chat says after "peli"), and its word is as much
commoner after each word they have before it as it is alone: "una peli" would cost more
than it did otherwise, its pair telling too little over the tier to be kept. After "vos" the
present is vos's: where the books leave its accent off or write tú's ("vos tenes", "vos
sabes"), the pair counts as the one with the vos form ("vos tenés", "vos sabés"), or the
keys would leave "vos tenes" as the books have it.

    python3 -m venv /tmp/venv && /tmp/venv/bin/pip install spylls
    /tmp/venv/bin/python scripts/build-spanish-vos.py <workdir> HEXKeyboard/TypingModel/es.hextm \\
        HEXKeyboard/TypingModel/es-vos.hextm

<workdir> is build-typing-model.py's: its uni/ counts are read (or made), and this script's
pairs are cached in <workdir>/vos/ (delete it after a change that adds candidates).
Downloads ~50 GB of ngrams, each file deleted once counted. Deterministic for the same inputs.
"""
import bisect, importlib.util, math, multiprocessing, os, re, struct, sys

HERE = os.path.dirname(os.path.abspath(__file__))
_spec = importlib.util.spec_from_file_location("build_typing_model", os.path.join(HERE, "build-typing-model.py"))
btm = importlib.util.module_from_spec(_spec)
sys.modules["build_typing_model"] = btm
_spec.loader.exec_module(btm)

BOOST = 3.2             # nats: ln 25, how much rarer the books have a vos form than its tú form
MIN_COUNT = 40          # a vos form the books have this often is a word
TWIN_RATIO = 2
EVIDENCE_RATIO = 2
JOINED = 11.0           # nats: "para la" costs 7.4, "para lo" 10.5; "llama la" 11.4
# Nats a vos form costs over its infinitive at least: "sabés" is 1.3 over "saber", "mirá" 1.0
# over "mirar", "disculpame" 0.7 under "disculpar".
OVER_INFINITIVE = {"present": 1.0, "imperative": 0.5, "clitic": -1.0, "clitics": -1.0}
# A form typed without tú's accent ("dejame") stays within this of its accented twin
# ("déjame"), so the decoder never reads it as the twin (TypingDecoder's accentMargin and
# accentCost: 2.0 and 1.0).
TWIN_SLACK = 2.5
# Verbs es_ES.dic lists form by form, without a conjugation flag.
EXTRA_VERBS = ("andar", "estar", "jugar", "poder")
# es.hextm's words that are vos's alone, and the tú word each is as common as at most.
VOS_TWINS = {"vos": "tú", "sos": "eres"}
# es.hextm's words that are vos forms and nothing else, raised like the new ones, as every -ir
# present it has is. Others the rule spells are words of their own ("tomate", "combate", "está")
# and keep their costs.
VOS_IN_BASE = (
    "vení", "decí", "hacé", "tené", "poné", "sabé",
    "fijate", "quedate", "imaginate", "callate", "sacate", "dejate", "cuidate",
)
# Everyday words of Argentina and Uruguay neither Hunspell list has, or has too rarely for the
# rule above, and the tiers of the ones a chat has most: word or word<TAB>tier a line.
CHAT_WORDS = "es-vos-chat-words.tsv"
# Everyday verbs of Argentina and Uruguay es_ES.dic lacks (es_AR.dic has a few, and no list the
# rest), conjugated as RLA-ES conjugates a regular verb.
REGIONAL_VERBS = (
    "laburar", "bancar", "morfar", "garpar", "chamuyar", "boludear", "pelotudear", "bardear", "manguear",
    "macanear", "chusmear", "chorear", "escabiar", "flashear", "bajonear", "coimear", "escrachar",
)
REGIONAL_LETTERS = 5
# Names es_AR.dic lists in lowercase, or accepts as a form of some other entry.
NOT_WORDS = {
    "felipe", "felipes", "irigoyen", "atacama", "atacamas", "salamanca", "salamancas", "lucas", "luca",
    "quique", "cari", "caris", "gila", "azua", "vichada", "payan",
}

VOWELS = "aeiouáéíóú"
ACCENTED = {"a": "á", "e": "é", "i": "í", "o": "ó", "u": "ú"}
THEME = {"ar": ("a", "á"), "er": ("e", "é"), "ir": ("i", "í"), "ír": ("í", "í")}
THIRD = ("ir", "ír")
SINGLE = ("me", "te", "lo", "la", "le", "los", "las", "les", "nos")
DOUBLE = tuple(a + b for a in ("me", "te", "se", "nos") for b in ("lo", "la", "los", "las"))
# Tú's diphthong or raised vowel in the stressed stem: cuentas, piensas, pides, juegas.
STEM_CHANGES = {"o": ("ue",), "e": ("ie", "i"), "u": ("ue",)}
VOS_ENDING = re.compile("[áéí]s?$")
TU_IMPERATIVE = {"decir": "di", "hacer": "haz", "poner": "pon", "venir": "ven", "tener": "ten", "salir": "sal"}


def vos_forms(infinitive):
    """Vos's own forms of a verb: (form, kind, pronouns)."""
    stem, end = infinitive[:-2], infinitive[-2:]
    if not any(c in VOWELS for c in stem):
        return
    plain, marked = THEME[end]
    yield stem + marked + "s", "present", ""
    yield stem + marked, "imperative", ""
    for clitics in SINGLE:
        yield stem + plain + clitics, "clitic", clitics
    for clitics in DOUBLE:
        yield stem + marked + clitics, "clitics", clitics


def stressed(stem):
    """Where the stem's last vowel is (never the silent u of "segu-ir"), or None."""
    for i in range(len(stem) - 1, -1, -1):
        if stem[i] in ACCENTED and not (stem[i] == "u" and i == len(stem) - 1 and stem[i - 1:i] in ("g", "q")):
            return i
    return None


def tu_stems(stem):
    """The stem as tú stresses it: itself, or with its last vowel's diphthong."""
    yield stem
    i = stressed(stem)
    if i is not None:
        for change in STEM_CHANGES.get(stem[i], ()):
            yield stem[:i] + change + stem[i + 1:]


def accent(stem):
    i = stressed(stem)
    return stem if i is None else stem[:i] + ACCENTED[stem[i]] + stem[i + 1:]


def tu_present(infinitive):
    stem, end = infinitive[:-2], infinitive[-2:]
    return [s + ("as" if end == "ar" else "es") for s in tu_stems(stem)]


def tu_with_pronouns(infinitive, clitics, double):
    """Tú's imperative with the same pronouns: "déjame", "cuéntame", "dime", "dímelo"."""
    stem, end = infinitive[:-2], infinitive[-2:]
    forms = [accent(s) + ("a" if end == "ar" else "e") + clitics for s in tu_stems(stem)]
    short = TU_IMPERATIVE.get(infinitive)
    if short:
        forms.append((accent(short) if double else short) + clitics)
    return forms


class Model:
    """An HXTM v3 model: its words' costs and its pairs' costs, in eighths of a nat."""

    def __init__(self, path):
        data = open(path, "rb").read()
        assert data[:4] == b"HXTM"
        version, words, pairs, blob, letters = struct.unpack_from("<5I", data, 4)
        assert version == 3 and data[24:28].rstrip(b"\0") == b"es", path
        at = 28
        scalar = {}
        for _ in range(letters):
            s, code, _, _ = struct.unpack_from("<IBBH", data, at)
            scalar[code] = chr(s)
            at += 8
        offsets = struct.unpack_from(f"<{words + 1}I", data, at)
        at += 4 * (words + 1)
        costs = data[at:at + words]
        at = (at + words + 3) & ~3
        self.first = struct.unpack_from(f"<{words + 1}I", data, at)
        at += 4 * (words + 1)
        self.seconds = struct.unpack_from(f"<{pairs}I", data, at)
        at += 4 * pairs
        self.pair_costs = data[at:at + pairs]
        text = data[len(data) - blob:]
        names = ["".join(scalar[c] for c in text[offsets[i]:offsets[i + 1]]) for i in range(words)]
        self.index = {w: i for i, w in enumerate(names)}
        self.cost = {w: costs[i] for i, w in enumerate(names)}

    def pair(self, first, second):
        """The cost of `second` after `first`, or None where the model keeps no such pair."""
        a, b = self.index.get(first), self.index.get(second)
        if a is None or b is None:
            return None
        at = bisect.bisect_left(self.seconds, b, self.first[a], self.first[a + 1])
        return self.pair_costs[at] if at < self.first[a + 1] and self.seconds[at] == b else None


def verbs(work):
    """Every verb es_ES.dic conjugates by rule, and EXTRA_VERBS."""
    path = os.path.join(work, "es_ES.dic")
    btm.fetch(btm.RLA_ES + "es_ES.dic", path)
    entry = re.compile("^([" + btm.LETTERS["es"] + "]+(?:ar|er|ir|ír))/(.*)$")
    found = set(EXTRA_VERBS)
    for line in open(path, encoding="utf-8"):
        m = entry.match(line.strip())
        if m and set(m.group(2)) & set("RIX"):
            found.add(m.group(1))
    return found


def declined(work):
    """The words es_ES.dic lists with a plural and their plurals, verbs aside: nouns and adjectives."""
    entry = re.compile("^([" + btm.LETTERS["es"] + "]+)/(.*)$")
    found = set()
    for line in open(os.path.join(work, "es_ES.dic"), encoding="utf-8"):
        m = entry.match(line.strip())
        if m and "S" in m.group(2) and not set(m.group(2)) & set("RIX"):
            found.update((m.group(1), m.group(1) + "s", m.group(1) + "es"))
    return found


def conjugation(work, infinitive):
    """Every form es_AR.aff's rules for a regular verb make of `infinitive`: its flags R, E and
    D, as es_AR.dic has "boludear/RED". Vos's present and imperative are among them."""
    path = os.path.join(work, "es_AR.aff")
    btm.fetch(btm.RLA_ES + "es_AR.aff", path)
    forms = set()
    for line in open(path, encoding="utf-8"):
        rule = line.split()
        if len(rule) >= 5 and rule[0] == "SFX" and rule[1] in ("R", "E", "D") and re.search(rule[4] + "$", infinitive):
            strip = "" if rule[2] == "0" else rule[2]
            forms.add(infinitive[:len(infinitive) - len(strip)] + ("" if rule[3] == "0" else rule[3]))
    return forms


def regional_verb_forms(work, model, counts, total):
    """REGIONAL_VERBS' forms that are words: form -> cost in nats, the books' and never less than
    its infinitive's."""
    found = {}
    for infinitive in REGIONAL_VERBS:
        most = counts.get(infinitive, 0)
        forms = conjugation(work, infinitive) | {infinitive} | {infinitive + pronoun for pronoun in SINGLE}
        forms |= {form for form, kind, _ in vos_forms(infinitive)
                  if kind == "clitics" or (kind == "clitic" and not joined(form, model))}
        for form in forms:
            if min(counts.get(form, 0), most) >= MIN_COUNT:
                found[form] = -math.log(min(counts[form], most) / total)
    return found


def vos_words(infinitives, counts, total, base):
    """Vos's forms that are words: form -> (cost in nats, kind, infinitive), and every form the
    rule spells, so no other list takes one this one left out."""
    def nats(count):
        return -math.log(count / total)
    found, spelled = {}, set()
    for infinitive in sorted(infinitives):
        spelled.update(form for form, _, _ in vos_forms(infinitive))
        if infinitive not in base:
            continue
        stem, end = infinitive[:-2], infinitive[-2:]
        marked = THEME[end][1]
        # -ís and -í are vosotros's present and yo's past too: no evidence of vos.
        third = end in THIRD
        evidence = 0 if third else counts.get(stem + marked, 0) + counts.get(stem + marked + "s", 0)
        floor = base[infinitive] / 8
        for form, kind, clitics in vos_forms(infinitive):
            count = counts.get(form, 0)
            if count < MIN_COUNT:
                continue
            if third and form not in VOS_IN_BASE and (kind == "imperative" or (kind == "present" and form not in base)):
                continue
            limit = floor + OVER_INFINITIVE[kind]
            if kind == "present":
                twins = [base[t] / 8 for t in tu_present(infinitive) if t in base and t != form]
                if twins:
                    limit = max(limit, min(twins))
            elif kind != "imperative":
                twin = max(counts.get(t, 0) for t in tu_with_pronouns(infinitive, clitics, kind == "clitics"))
                if twin >= TWIN_RATIO * count:
                    limit = max(limit, nats(twin))
                elif evidence < EVIDENCE_RATIO * count:
                    continue
            cost = max(nats(count) - BOOST, limit)
            if form not in found or cost < found[form][0]:
                found[form] = (cost, kind, infinitive)
    return found, spelled


def regional_check(args):
    work, words = args
    from spylls.hunspell import Dictionary
    for locale in ("es_AR",) + btm.RLA_ES_LOCALES:
        for ext in ("dic", "aff"):
            btm.fetch(f"{btm.RLA_ES}{locale}.{ext}", os.path.join(work, f"{locale}.{ext}"))
    here = Dictionary.from_files(os.path.join(work, "es_AR"))
    elsewhere = [Dictionary.from_files(os.path.join(work, locale)) for locale in btm.RLA_ES_LOCALES]
    return [w for w in words if here.lookup(w) and not any(d.lookup(w) for d in elsewhere)]


def regional_words(work, counts, base, spelled, workers):
    """The words only es_AR accepts, as common as es.hextm's rarest, cached in <workdir>/vos/regional.txt."""
    path = os.path.join(work, "vos", "regional.txt")
    if not os.path.exists(path):
        least = min(counts[w] for w in base)
        candidates = sorted(w for w, c in counts.items() if c >= least and len(w) >= 4 and w not in base)
        regional_check((work, []))  # downloads the lists once, before the workers read them
        chunks = [candidates[i::workers] for i in range(workers)]
        with multiprocessing.Pool(workers) as pool:
            accepted = sorted(set().union(*map(set, pool.map(regional_check, [(work, c) for c in chunks]))))
        with open(path + ".part", "w", encoding="utf-8") as f:
            f.write("".join(w + "\n" for w in accepted))
        os.replace(path + ".part", path)
    return [w for w in open(path, encoding="utf-8").read().split()
            if len(w) >= REGIONAL_LETTERS and w not in spelled and w not in NOT_WORDS and not VOS_ENDING.search(w)]


def count_unigrams(job):
    return btm.count_unigrams(job)


def count_pairs(job):
    return btm.count_pairs(job)


def load_vocab(path):
    btm.load_vocab(path)


def unigram_counts(work, workers):
    with multiprocessing.Pool(workers) as pool:
        files = pool.map(count_unigrams, [("es", u, work) for u in btm.urls("es", 1)])
    counts = {}
    for p in files:
        for line in open(p, "rb"):
            w, c = line.rstrip(b"\n").split(b"\t")
            w = w.decode("utf-8")
            counts[w] = counts.get(w, 0) + int(c)
    return counts, sum(counts.values())


def chat_words():
    """CHAT_WORDS' words, each with its tier's cost in nats, or None without a tier."""
    words = {}
    for line in open(os.path.join(HERE, CHAT_WORDS), encoding="utf-8"):
        if not line.strip() or line.startswith("#"):
            continue
        word, _, tier = line.rstrip("\n").partition("\t")
        assert re.fullmatch("[" + btm.LETTERS["es"] + "]+", word) and word not in words, word
        words[word] = (float(tier) if "." in tier else btm.TIER_COST[tier]) if tier else None
    return words


def joined(word, model):
    """Whether two of the model's words spell `word` as a pair it keeps, JOINED nats or less together."""
    for i in range(1, len(word)):
        pair = model.pair(word[:i], word[i:])
        if pair is not None and (model.cost[word[:i]] + pair) / 8 <= JOINED:
            return True
    return False


def select(work, model, counts, total, workers):
    """The words to add or raise: word -> (cost in nats, why), every candidate included."""
    base = model.cost
    for w, c in base.items():
        if btm.cost(counts.get(w, 0) / total) != c:
            sys.exit(f"{w}: es.hextm has it at {c / 8} nats, these counts at {btm.cost(counts.get(w, 0) / total) / 8}")
    forms, spelled = vos_words(verbs(work), counts, total, base)
    words = {}
    for w, (cost, kind, infinitive) in forms.items():
        if w in base:
            raised = w in VOS_IN_BASE or (kind == "present" and infinitive[-2:] in THIRD)
            if raised and cost < base[w] / 8:
                words[w] = (cost, kind)
        elif not (kind == "clitic" and joined(w, model)):
            words[w] = (cost, kind)
    for w, twin in VOS_TWINS.items():
        words[w] = (max(base[w] / 8 - BOOST, base[twin] / 8), "vos")
    for w in regional_words(work, counts, base, spelled, workers):
        words[w] = (-math.log(counts[w] / total), "regional")
    chat = chat_words()
    for w in chat:
        if w not in base and counts.get(w, 0) >= MIN_COUNT:
            words.setdefault(w, (-math.log(counts[w] / total), "extra"))
    for w, cost in regional_verb_forms(work, model, counts, total).items():
        if w not in base:
            words.setdefault(w, (cost, "regional verb"))
    # A form typed without tú's accent is never read as its accented twin ("dejame" stays, not
    # "déjame"), unless the twin is a noun: then the form is the noun typed without its accent.
    by_fold = {}
    for w in base:
        by_fold.setdefault(btm.fold(w), []).append(w)
    nouns = declined(work)
    for w, (cost, why) in list(words.items()):
        if why == "clitic":
            twins = [t for t in by_fold.get(btm.fold(w), ()) if t != w]
            if any(t in nouns for t in twins):
                del words[w]
            elif twins and cost > min(base[t] for t in twins) / 8 + TWIN_SLACK:
                words[w] = (min(base[t] for t in twins) / 8 + TWIN_SLACK, why)
    # A word with a tier that es.hextm has is one of the list's too; main() gives the tiers.
    for w, tier in chat.items():
        if tier is not None and w not in words:
            if w not in base:
                sys.exit(f"{w}: {CHAT_WORDS} gives it a tier, and no rule finds it")
            words[w] = (-math.log(counts[w] / total), "extra")
    return words


def main(work, base_path, out_path):
    vos = os.path.join(work, "vos")
    for d in (os.path.join(work, "raw"), os.path.join(work, "uni"), os.path.join(vos, "raw"), os.path.join(vos, "bi")):
        os.makedirs(d, exist_ok=True)
    workers = int(os.environ.get("WORKERS", "12"))
    counts, total = unigram_counts(work, workers)
    model = Model(base_path)
    base = model.cost
    words = select(work, model, counts, total, workers)
    cutoff = max(base.values())

    # Pairs are counted over every candidate, so the cache outlives a change of the costs.
    pair_vocab = os.path.join(vos, "vocab-pairs.tsv")
    with open(pair_vocab, "w", encoding="utf-8") as f:
        for w in sorted(set(base) | set(words)):
            f.write(f"{w}\t{counts[w]}\n")
    with multiprocessing.Pool(workers, initializer=load_vocab, initargs=(pair_vocab,)) as pool:
        files = pool.map(count_pairs, [("es", u, vos) for u in btm.urls("es", 2)])

    tiers = {w: tier for w, tier in chat_words().items() if tier is not None}
    vocab = {w: counts[w] for w in base}
    weight, tiered = {}, {}
    for w, (cost, why) in words.items():
        if btm.cost(math.exp(-tiers.get(w, cost))) <= cutoff:
            ruled = max(1, round(total * math.exp(-cost)))
            vocab[w] = max(1, round(total * math.exp(-tiers[w]))) if w in tiers else ruled
            weight[w] = ruled / counts[w]
            tiered[w] = vocab[w] / ruled
    pairs = {}
    for p in files:
        for line in open(p, "rb"):
            k, c = line.rstrip(b"\n").split(b"\t")
            a, b = k.decode("utf-8").split(" ")
            if a in vocab and b in vocab:
                pairs[k] = pairs.get(k, 0) + int(c)
    # After "vos" a present without its accent is the vos form.
    present = {btm.fold(w): w for w, (_, why) in words.items() if why == "present" and w in vocab}
    for k in [k for k in pairs if k.startswith(b"vos ")]:
        form = present.get(k.decode("utf-8").split(" ")[1])
        if form:
            key = ("vos " + form).encode("utf-8")
            pairs[key] = pairs.get(key, 0) + pairs.pop(k)
    # A pair after a word a rule raised is as common as the rule made the word: P(second |
    # first) stays the books'. A tier that raises a word says nothing of what follows it, so
    # those pairs stay as many and tell less (one that lowers it lowers them with it); and
    # its word is as much commoner after each word the books have before it as it is alone
    # ("una peli", "el finde"), or the tier would cost it there.
    def scaled(k, c):
        first, second = k.decode("utf-8").split(" ")
        return round(c * weight.get(first, 1) * min(1, tiered.get(first, 1)) * tiered.get(second, 1))
    pairs = {k: scaled(k, c) for k, c in pairs.items()}
    btm.write_model("es", vocab, total, pairs, out_path)

    # Every word the rules found, in the model or too rare for it: the keyboard's list of what
    # Spanish with vos adds to the words the iPhone's dictionary knows.
    valid_path = (out_path[:-6] if out_path.endswith(".hextm") else out_path) + ".valid"
    with open(valid_path, "w", encoding="utf-8", newline="\n") as f:
        for w in sorted(words, key=lambda w: w.encode("utf-8")):
            f.write(w + "\n")
    added = sum(w not in base for w in vocab)
    print(f"{out_path}: {added} words added, {sum(w in base for w in weight)} of es.hextm's at another cost")
    print(f"{valid_path}: {len(words)} words, {sum(w not in vocab for w in words)} of them outside the model")


if __name__ == "__main__":
    if len(sys.argv) != 4:
        sys.exit(__doc__)
    main(*sys.argv[1:])
