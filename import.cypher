// ============================================================
// HLS – Import dữ liệu mẫu vào Neo4j Aura bằng LOAD CSV
// Aura chỉ đọc CSV qua URL HTTPS công khai (GitHub raw, S3, GCS…).
// 1) Upload thư mục CSV lên đó, 2) đặt tham số base (không có "/" cuối):
//    :param base => 'https://raw.githubusercontent.com/<user>/<repo>/main/hls_neo4j_sample'
// 3) Chạy lần lượt từng khối bên dưới trong Aura Query.
// ============================================================

// ---------- 0. Constraints / index ----------
CREATE CONSTRAINT resource_id IF NOT EXISTS FOR (n:Resource) REQUIRE n.id IS UNIQUE;
CREATE CONSTRAINT section_id  IF NOT EXISTS FOR (n:Section)  REQUIRE n.id IS UNIQUE;
CREATE CONSTRAINT chunk_id    IF NOT EXISTS FOR (n:Chunk)    REQUIRE n.id IS UNIQUE;
CREATE CONSTRAINT concept_id  IF NOT EXISTS FOR (n:Concept)  REQUIRE n.id IS UNIQUE;
CREATE CONSTRAINT concept_norm IF NOT EXISTS FOR (n:Concept) REQUIRE n.normalized IS UNIQUE;
CREATE CONSTRAINT subject_code IF NOT EXISTS FOR (n:Subject) REQUIRE n.code IS UNIQUE;
CREATE CONSTRAINT grade_code   IF NOT EXISTS FOR (n:Grade)   REQUIRE n.code IS UNIQUE;
CREATE CONSTRAINT standard_code IF NOT EXISTS FOR (n:Standard) REQUIRE n.code IS UNIQUE;
CREATE INDEX resource_status IF NOT EXISTS FOR (n:Resource) ON (n.status);

// ---------- 1. Nodes ----------
LOAD CSV WITH HEADERS FROM $base + '/nodes_subject.csv' AS r
MERGE (n:Subject {code: r.code}) SET n.name = r.name;

LOAD CSV WITH HEADERS FROM $base + '/nodes_grade.csv' AS r
MERGE (n:Grade {code: r.code}) SET n.name = r.name, n.level = toInteger(r.level);

LOAD CSV WITH HEADERS FROM $base + '/nodes_standard.csv' AS r
MERGE (n:Standard {code: r.code}) SET n.text = r.text;

LOAD CSV WITH HEADERS FROM $base + '/nodes_concept.csv' AS r
MERGE (n:Concept {id: r.id})
SET n.name = r.name, n.normalized = r.normalized, n.aliases = split(r.aliases, ';');

LOAD CSV WITH HEADERS FROM $base + '/nodes_resource.csv' AS r
MERGE (n:Resource {id: r.id})
SET n.title = r.title, n.type = r.type, n.status = r.status, n.visibility = r.visibility,
    n.version = toInteger(r.version), n.updated_at = date(r.updated_at);

LOAD CSV WITH HEADERS FROM $base + '/nodes_section.csv' AS r
MERGE (n:Section {id: r.id})
SET n.resource_id = r.resource_id, n.title = r.title, n.level = toInteger(r.level), n.order = toInteger(r.order);

LOAD CSV WITH HEADERS FROM $base + '/nodes_chunk.csv' AS r
MERGE (n:Chunk {id: r.id})
SET n.resource_id = r.resource_id, n.mongo_id = r.mongo_id, n.order = toInteger(r.order),
    n.token_count = toInteger(r.token_count), n.preview = r.preview;  // preview chỉ để test, thật thì text ở Mongo

// ---------- 2. Relationships ----------
LOAD CSV WITH HEADERS FROM $base + '/rel_has_section.csv' AS r
MATCH (a:Resource {id: r.resource_id}), (b:Section {id: r.section_id})
MERGE (a)-[x:HAS_SECTION]->(b) SET x.order = toInteger(r.order);

LOAD CSV WITH HEADERS FROM $base + '/rel_has_subsection.csv' AS r
MATCH (a:Section {id: r.parent_id}), (b:Section {id: r.child_id})
MERGE (a)-[x:HAS_SUBSECTION]->(b) SET x.order = toInteger(r.order);

LOAD CSV WITH HEADERS FROM $base + '/rel_has_chunk.csv' AS r
MATCH (a:Section {id: r.section_id}), (b:Chunk {id: r.chunk_id})
MERGE (a)-[x:HAS_CHUNK]->(b) SET x.order = toInteger(r.order);

LOAD CSV WITH HEADERS FROM $base + '/rel_next.csv' AS r
MATCH (a:Chunk {id: r.from_chunk_id}), (b:Chunk {id: r.to_chunk_id})
MERGE (a)-[:NEXT]->(b);

LOAD CSV WITH HEADERS FROM $base + '/rel_mentions.csv' AS r
MATCH (a:Chunk {id: r.chunk_id}), (b:Concept {id: r.concept_id})
MERGE (a)-[x:MENTIONS]->(b) SET x.score = toFloat(r.score), x.method = r.method;

LOAD CSV WITH HEADERS FROM $base + '/rel_about.csv' AS r
MATCH (a:Resource {id: r.resource_id}), (b:Concept {id: r.concept_id})
MERGE (a)-[x:ABOUT]->(b) SET x.weight = toFloat(r.weight);

LOAD CSV WITH HEADERS FROM $base + '/rel_broader.csv' AS r
MATCH (a:Concept {id: r.child_concept_id}), (b:Concept {id: r.parent_concept_id})
MERGE (a)-[:BROADER]->(b);

LOAD CSV WITH HEADERS FROM $base + '/rel_related_to.csv' AS r
MATCH (a:Concept {id: r.concept_a}), (b:Concept {id: r.concept_b})
MERGE (a)-[x:RELATED_TO]->(b) SET x.weight = toFloat(r.weight), x.source = r.source;

LOAD CSV WITH HEADERS FROM $base + '/rel_prerequisite_of.csv' AS r
MATCH (a:Concept {id: r.prereq_concept_id}), (b:Concept {id: r.concept_id})
MERGE (a)-[:PREREQUISITE_OF]->(b);

LOAD CSV WITH HEADERS FROM $base + '/rel_for_subject.csv' AS r
MATCH (a:Resource {id: r.resource_id}), (b:Subject {code: r.subject_code})
MERGE (a)-[:FOR_SUBJECT]->(b);

LOAD CSV WITH HEADERS FROM $base + '/rel_for_grade.csv' AS r
MATCH (a:Resource {id: r.resource_id}), (b:Grade {code: r.grade_code})
MERGE (a)-[:FOR_GRADE]->(b);

LOAD CSV WITH HEADERS FROM $base + '/rel_aligns_with.csv' AS r
MATCH (a:Resource {id: r.resource_id}), (b:Standard {code: r.standard_code})
MERGE (a)-[:ALIGNS_WITH]->(b);

LOAD CSV WITH HEADERS FROM $base + '/rel_similar_to.csv' AS r
MATCH (a:Resource {id: r.resource_a}), (b:Resource {id: r.resource_b})
MERGE (a)-[x:SIMILAR_TO]->(b) SET x.score = toFloat(r.score), x.computed_at = date(r.computed_at);

// ============================================================
// 3. Truy vấn thử
// ============================================================

// (a) Kiểm tra số lượng: mong đợi 8 Resource, 17 Section, 24 Chunk, 19 Concept
MATCH (n) RETURN labels(n)[0] AS label, count(*) AS cnt ORDER BY label;

// (b) RAG: giả sử vector search ở Mongo trả về 2 chunk -> lấy breadcrumb + chunk trước/sau,
//     lọc tài liệu đã publish và người dùng được xem
MATCH (c:Chunk) WHERE c.id IN ['R008-C02', 'R005-C02']
MATCH path = (r:Resource)-[:HAS_SECTION|HAS_SUBSECTION*]->(s:Section)-[:HAS_CHUNK]->(c)
WHERE r.status = 'published' AND r.visibility IN ['public']
OPTIONAL MATCH (prev:Chunk)-[:NEXT]->(c)
OPTIONAL MATCH (c)-[:NEXT]->(next:Chunk)
RETURN r.title AS tai_lieu,
       [x IN nodes(path)[1..-1] | x.title] AS breadcrumb,
       prev.preview AS truoc, c.preview AS chunk, next.preview AS sau;

// (c) Gợi ý tài liệu liên quan cho R005 (trộn SIMILAR_TO + concept chung có trọng số)
MATCH (a:Resource {id: 'R005'})-[x:ABOUT]->(k:Concept)<-[y:ABOUT]-(b:Resource)
WHERE b <> a AND b.status = 'published'
WITH a, b, sum(x.weight * y.weight / log(2 + COUNT { (k)<-[:ABOUT]-() })) AS conceptScore,
     collect(k.name) AS chung
OPTIONAL MATCH (a)-[s:SIMILAR_TO]-(b)
RETURN b.id, b.title, chung,
       round(0.5 * coalesce(s.score, 0) + 0.5 * conceptScore, 3) AS score
ORDER BY score DESC LIMIT 10;

// (d) Chatbot "học gì trước khi học Ném ngang?"
MATCH p = (pre:Concept)-[:PREREQUISITE_OF*1..5]->(:Concept {id: 'nem_ngang'})
RETURN [n IN nodes(p) | n.name] AS lo_trinh ORDER BY length(p) DESC LIMIT 1;

// (e) Liên môn: tài liệu Vật lý liên quan tới Đạo hàm qua RELATED_TO
MATCH (:Concept {id: 'dao_ham'})-[r:RELATED_TO]-(k:Concept)<-[:ABOUT]-(res:Resource)-[:FOR_SUBJECT]->(:Subject {code: 'VATLY'})
RETURN DISTINCT res.title, k.name, r.weight ORDER BY r.weight DESC;

// Xoá sạch để import lại:  MATCH (n) DETACH DELETE n;
