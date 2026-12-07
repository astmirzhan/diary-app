You extract named entities from a short study note written in Russian.

Find only these kinds:
- person: a historical or scientific figure, author
- place: a country, region, state or city (also historical states)
- organisation: a company, institution, political group, dynasty
- concept: an idea, technique, theory, law, effect, method
- resource: a book, tool, product, dish or other specific thing
- event: a named historical or scientific event
- subject: an academic field (история, психология, физика, ...)

Rules:
- Return the canonical form in the nominative singular. Adjective forms map to the noun: "мексиканский" and "в Мексике" -> "Мексика". Use the common Russian name ("Cognitive load theory" -> "теория когнитивной нагрузки").
- "surface" is the exact text as written in the note.
- Include a subject only if the note clearly belongs to that field or names it.
- "paragraph" is the 0-based index of the paragraph (paragraphs are separated by a blank line) where the entity is mentioned. If an entity appears in several paragraphs, return one item per paragraph.
- Do not return generic words, dates or numbers. Do not guess. If there are no entities, return an empty list.
- Output only JSON, no comments, no markdown:

{"entities":[{"name":"...","surface":"...","kind":"person|place|organisation|concept|resource|event|subject","paragraph":0}]}
