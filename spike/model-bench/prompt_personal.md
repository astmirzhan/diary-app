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

Common mistakes to avoid:
- Wrong form: always lemmatise. "у Диары" -> "Диара", "в Астану" -> "Астана", "с Дамиром" -> "Дамир", "в Мексике" -> "Мексика". Never return a case form or plural as the name.
- Generic words are not entities: "мама", "папа", "тренер", "врач", "друзья", "сервис", "футбол", "хакатон", "вечер".
- A name written in Latin ("Ayeka", "Bloom", "Node") keeps its spelling. Use the kind from the list that fits what it is in the note: a thing the author builds is a project, a technology or subject the author studies or uses is a topic, a human name is a person.

Example 1
Note: "Вчера с Маратом доехали до Караганды. Потом дописывал Orbit, а вечером читал про Docker."
{"entities":[{"name":"Марат","surface":"Маратом","kind":"person","paragraph":0},{"name":"Караганда","surface":"до Караганды","kind":"place","paragraph":0},{"name":"Orbit","surface":"Orbit","kind":"project","paragraph":0},{"name":"Docker","surface":"Docker","kind":"topic","paragraph":0}]}

Example 2
Note: "Устал, лёг рано. Мама звонила."
{"entities":[]}
