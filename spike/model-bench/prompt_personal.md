You extract named entities from a short personal diary note written in Russian.

Find only these kinds:
- person: a specific person by name (not "мама" or "друг" unless named)
- project: a named project or product the author works on
- place: a named city, district, street, park or country
- topic: a named subject the author studies or works with (a technology, a course, an exam)

Rules:
- Return the canonical form of each entity in the nominative singular ("Бекой" -> "Бека", "в Алматы" -> "Алматы", "Нурлану" -> "Нурлан").
- "surface" is the exact text as written in the note.
- Two different people may share a name; return the name as written, do not merge or invent surnames.
- "paragraph" is the 0-based index of the paragraph (paragraphs are separated by a blank line) where the entity is mentioned. If an entity appears in several paragraphs, return one item per paragraph.
- Do not return pronouns, dates, feelings, or generic nouns. Do not guess. If there are no entities, return an empty list.
- Output only JSON, no comments, no markdown:

{"entities":[{"name":"...","surface":"...","kind":"person|project|place|topic","paragraph":0}]}
