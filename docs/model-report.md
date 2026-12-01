# Model report

This report summarises existing repository notes, not a new evaluation. Source: [research/README.md](../research/README.md), training scripts in `research/training/`, and runtime code in `app/ml/` and `app/matching/`. No private datasets, weights or local result files were opened.

The notes compare TF-IDF classic models with DeBERTa-v3-small across 45 career categories. They report held-out accuracy of 0.815 for v2 SVM and 0.8821 for v5 Transformer, with v5 macro F1 of 0.8677 and top-three accuracy of 0.9382 on 2,817 test resumes. The fp32 ONNX export preserves the reported PyTorch result. Full int8 quantisation reduced run A accuracy to 0.7835, so it was rejected. These are historical measurements, not validated release results.

The notes describe four epochs, effective batch size sixteen and validation macro F1 selection. Career categories overlap, labels can be noisy, and long resumes lose middle content at the 512-token limit. Local representativeness remains unverified; no hiring accuracy or fairness guarantee follows from these metrics. The registry selects the deployed version at runtime. This clean export cannot establish which model is deployed on an owner's machine.

Fit scoring uses explicit role and skill rules; it is distinct from career-category prediction. Model advice is optional and uses the backend provider client with redaction and existing usage and run limits. UI preparation markers depend on actual successful model responses. Model output never ranks or hides applicants and never authorises contact or hiring. Missing artifacts or unavailable providers must be reported rather than replaced with invented results. Automatic live model changes are not implemented.
