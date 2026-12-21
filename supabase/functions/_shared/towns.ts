/**
 * The towns a person can pick as theirs for rules about the weather (#297):
 * a town and never an address, and one from this list, so that is all we are
 * ever told. Rounded to about a kilometre, which is all a forecast is asked for.
 */
export interface Town {
  id: string;
  name: string;
  lat: number;
  lon: number;
}

const LIST = `
København 55.68 12.57
Aarhus 56.16 10.2
Odense 55.4 10.39
Aalborg 57.05 9.92
Esbjerg 55.47 8.45
Randers 56.46 10.04
Horsens 55.86 9.85
Kolding 55.49 9.47
Vejle 55.71 9.54
Roskilde 55.64 12.08
Herning 56.14 8.98
Silkeborg 56.17 9.55
Hørsholm 55.88 12.5
Helsingør 56.04 12.61
Næstved 55.23 11.76
Viborg 56.45 9.4
Fredericia 55.57 9.75
Køge 55.46 12.18
Holstebro 56.36 8.62
Taastrup 55.65 12.3
Slagelse 55.4 11.35
Hillerød 55.93 12.31
Holbæk 55.72 11.71
Sønderborg 54.91 9.79
Svendborg 55.06 10.61
Hjørring 57.46 9.98
Frederikshavn 57.44 10.54
Nørresundby 57.06 9.92
Ringsted 55.44 11.79
Haderslev 55.25 9.49
Ølstykke 55.79 12.16
Skive 56.57 9.03
Birkerød 55.85 12.43
Farum 55.81 12.36
Skanderborg 56.04 9.93
Nyborg 55.31 10.79
Nykøbing Falster 54.77 11.87
Lillerød 55.87 12.35
Kalundborg 55.68 11.1
Frederikssund 55.84 12.07
Aabenraa 55.04 9.42
Solrød Strand 55.53 12.22
Middelfart 55.51 9.73
Grenaa 56.41 10.88
Ikast 56.14 9.16
Korsør 55.33 11.14
Varde 55.62 8.48
Rønne 55.1 14.71
Værløse 55.78 12.37
Thisted 56.96 8.69
Nakskov 54.83 11.14
Brønderslev 57.27 9.94
Bjerringbro 56.38 9.66
Frederiksværk 55.97 12.02
Dragør 55.59 12.67
Hobro 56.64 9.79
Odder 55.97 10.15
Hedensted 55.77 9.7
Vordingborg 55.01 11.91
Haslev 55.32 11.96
Jyderup 55.66 11.4
Lemvig 56.55 8.31
Struer 56.49 8.58
Ringkøbing 56.09 8.24
Skjern 55.95 8.5
Grindsted 55.76 8.93
Billund 55.73 9.11
Vejen 55.48 9.14
Ribe 55.33 8.77
Tønder 54.94 8.86
Faaborg 55.1 10.24
Assens 55.27 9.9
Kerteminde 55.45 10.66
Bogense 55.57 10.09
Otterup 55.52 10.4
Ringe 55.24 10.48
Rudkøbing 54.94 10.71
Ærøskøbing 54.89 10.41
Maribo 54.77 11.5
Nykøbing Sjælland 55.93 11.67
Nykøbing Mors 56.79 8.86
Skagen 57.72 10.59
Sæby 57.33 10.52
Løgstør 56.97 9.25
Aars 56.8 9.51
Støvring 56.88 9.84
Hadsten 56.33 10.05
Hammel 56.26 9.86
Ebeltoft 56.19 10.68
Hornslet 56.32 10.32
Brande 55.94 9.13
Give 55.85 9.24
Juelsminde 55.71 10.02
Samsø 55.87 10.61
Læsø 57.27 11
Anholt 56.71 11.52
Sorø 55.43 11.56
Præstø 55.12 12.04
Stege 54.99 12.28
Store Heddinge 55.31 12.39
Gilleleje 56.12 12.31
Helsinge 56.02 12.2
Humlebæk 55.96 12.53
Lyngby 55.77 12.5
Ballerup 55.73 12.36
Gladsaxe 55.73 12.48
Ishøj 55.61 12.35
Greve 55.58 12.3
Nexø 55.06 15.13
`;

/** "Nykøbing Falster" as an id: "nykoebing-falster". */
const idOf = (name: string) =>
  name.toLowerCase().replace(/æ/g, "ae").replace(/ø/g, "oe").replace(/å/g, "aa").replace(/ /g, "-");

export const TOWNS: readonly Town[] = LIST.trim()
  .split("\n")
  .map((line) => {
    const [, name, lat, lon] = /^(.+) ([\d.]+) ([\d.]+)$/.exec(line)!;
    return { id: idOf(name), name, lat: Number(lat), lon: Number(lon) };
  })
  .sort((a, b) => a.name.localeCompare(b.name, "da"));

export const townOf = (id: unknown): Town | null => TOWNS.find((t) => t.id === id) ?? null;
