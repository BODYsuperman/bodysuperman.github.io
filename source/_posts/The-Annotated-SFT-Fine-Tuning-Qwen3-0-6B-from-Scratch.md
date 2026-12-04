---
title: "The Annotated SFT: Fine-Tuning Qwen3-0.6B from Scratch"
date: 2026-9-20 12:00:00
updated: 2026-10-09 12:00:00
comments: true
categories:
  - AI
  - LLM
  - SFT
  - ModelScope
  - HuggingFace
tags:
  - SFT
  - LLM Fine-Tuning
  - ModelScope
  - HuggingFace
  - Qwen3
  - Python
  - Transformers
  - LoRA
  - Deep Learning
  - BaseModel
  - CUDA
---

- [Introduction](#introduction)
- [What is LLM Fine-Tuning](#what-is-llm-fine-tuning)
- [The Fine-Tuning Workflow](#the-fine-tuning-workflow)
  - [Model Selection](#model-selection)
  - [Data Preparation](#data-preparation)
  - [Training Methods](#training-methods)
  - [Model Validation](#model-validation)
- [Hands-On: SFT Qwen3-0.6B from Scratch](#hands-on-sft-qwen3-06b-from-scratch)
  - [Setup: Model and Data](#setup-model-and-data)
  - [Step 1: Chat Template](#step-1-chat-template)
  - [Step 2: Answer Mask](#step-2-answer-mask)
  <!--more-->
  - [Step 3: Loss Function](#step-3-loss-function)
  - [Step 4: Training Loop](#step-4-training-loop)
  - [Step 5: Inference Verification](#step-5-inference-verification)
- [Pitfalls: Overfitting and Catastrophic Forgetting](#pitfalls-overfitting-and-catastrophic-forgetting)
- [FAQ](#faq)
- [Summary](#summary)

<a name="introduction"></a>

## Introduction

Fine-tuning is the key technique for adapting a general-purpose Large Language Model (LLM) to a specific task, style, domain, or preference. It takes a model that already has general capabilities and continues training its parameters on targeted data.

But before you reach for fine-tuning, know this: **it is not always the right first move**. For a concrete task, always try lightweight approaches first — Prompt Engineering or Retrieval-Augmented Generation (RAG). Only when those fail to deliver the expected results should you consider fine-tuning.

![Diagnose the problem first: unclear expression → Prompt, missing knowledge → RAG, unstable behavior → fine-tuning, real-world execution → Agent](2-2-1.png)

One practical note up front: unless stated otherwise, most guides recommend starting from an **Instruct model**, especially for dialogue and Q&A tasks. An Instruct model has already been instruction-tuned — it "understands human language." You only need a small amount of domain data to adjust its style, format, or specialized knowledge; its original conversational ability is preserved, and training costs stay low. If your dataset is small (say, fewer than 300 examples), the Instruct version is almost always the safer choice.

<a name="what-is-llm-fine-tuning"></a>

## What is LLM Fine-Tuning

Fine-tuning means continuing to train the parameters of an already pre-trained (or generally capable) model with task-specific data, so it adapts to a particular task, style, domain, or preference.

Its core value shows up in three ways:

| Value                          | What it means                                                                                                                    |
| ------------------------------ | -------------------------------------------------------------------------------------------------------------------------------- |
| **Stronger task execution**    | Significantly improves reliability and accuracy on a specific task, better matching real application needs                       |
| **Customized output behavior** | Makes the model generate content in the expected tone and format — consistent, reliable, spec-compliant                          |
| **Injected domain knowledge**  | Internalizes domain terminology, rules, and business logic into model parameters, boosting performance in professional scenarios |

<a name="the-fine-tuning-workflow"></a>

## The Fine-Tuning Workflow

The end-to-end fine-tuning pipeline has four stages:

```
Model Selection  →  Data Preparation  →  Fine-Tuning Training  →  Model Validation
```

<a name="model-selection"></a>

### Model Selection

For Supervised Fine-Tuning (SFT), model selection boils down to two questions: **Base model or Instruct model**, and **how large**.

For the vast majority of applications, start with an **Instruct model**. It has already gone through instruction tuning and preference alignment on top of the Base model, so it understands instructions and converses well out of the box. That lowers the bar for data preparation and training, and fits common tasks like customer support, content generation, structured output, and multi-turn dialogue.

A **Base model** suits highly customized scenarios: the task format is unusual, or your team has a large volume of high-quality domain data and wants deep adaptation starting from the base state.

On size: bigger models are generally more capable, but they cost more in GPU memory, training, and inference. The model is not "the bigger the better" — choose based on task complexity, hardware, latency requirements, and deployment cost. In practice, start with a cost-controllable small/medium Instruct model, validate, and only scale up if evaluation demands it.

A quick reference by task type:

| Task                                     | Recommended starting point                  |
| ---------------------------------------- | ------------------------------------------- |
| Intent recognition, text classification  | Instruct, 1B–7B                             |
| Customer-support FAQ / ticket assistance | Instruct, 1B–14B                            |
| Enterprise knowledge-base Q&A / RAG      | Instruct, 7B–14B; complex scenarios 14B–32B |
| NL2SQL (natural language → SQL)          | Instruct, 7B–14B; complex scenarios 14B–32B |
| Local lightweight / edge deployment      | Instruct, 0.5B–4B                           |

These are initial selection references only — the final choice must be settled by task evaluation. For most business fine-tuning projects, run baseline experiments with a 7B/8B or 14B Instruct model; if evaluation reveals weak complex reasoning, long-context understanding, or unstable structured output, upgrade to 32B or larger.

<a name="data-preparation"></a>

### Data Preparation

When fine-tuning an LLM, **data is the decisive factor** — model performance depends heavily on training-data quality. By source and accessibility, data falls into two categories: public and private.

**Public datasets** are easy to obtain and usually an excellent starting point:

- [Hugging Face Hub](https://huggingface.co/datasets) — an indispensable resource hosting thousands of datasets, easily accessible through the `datasets` library. Filter by task type (text generation, summarization, etc.), language, and license to quickly find what you need.
- [ModelScope](https://modelscope.cn/datasets) — Alibaba's open model platform, offering high-quality open-source models and datasets across NLP, computer vision, and multimodal tasks.

**Private data sources** are datasets owned by an enterprise or organization, often protected by copyright or privacy restrictions and limited to internal or authorized use:

| Source                       | Examples                                                                     | Good for                                                                                                                 |
| ---------------------------- | ---------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------ |
| Internal documents           | Product manuals, policies, technical docs, historical reports, meeting notes | Strengthening the model's understanding of company knowledge, processes, and terminology                                 |
| User feedback & support data | Customer inquiries, complaints, reviews, after-sales tickets                 | Teaching the model to understand customer issues, improve support-reply style, and classify problems                     |
| Business system data         | Orders, transactions, medical records, QC records, device logs               | After de-identification and processing: classification, extraction, summarization, risk identification, anomaly analysis |

Private data is rarely prepared with model fine-tuning in mind, so it typically needs cleaning, structuring, and labeling first. To build a high-quality domain-specific training set, an internal expert team or an external crowdsourcing platform can systematically organize and annotate the raw data. Automation tools also help — for example, the open-source **EasyDataset** project. With a human-in-the-loop workflow, enterprises can turn private knowledge into high-quality fine-tuning data more efficiently.

Once you have a dataset, it still needs to be converted into the specific format required for training — and as we will see in the implementation, different training methods require different data shapes.

<a name="training-methods"></a>

### Training Methods

The training stage is where the model actually adapts to your task data. Fed with prepared data, the model continues learning on top of its pre-trained capabilities, gradually adapting to the target data format, answer style, domain knowledge, or preferences.

![The fine-tuning loop: training data → model → generated response vs. correct answer → loss → parameter update](2-2-2.png)

By **training objective and data form**, LLM fine-tuning splits into several methods:

| Method                                                | Data form                                                        | Goal                                                                                                        | Cost / complexity               |
| ----------------------------------------------------- | ---------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------- | ------------------------------- |
| **SFT** (Supervised Fine-Tuning)                      | Labeled pairs: instruction→answer, question→answer, input→output | Maximize the probability of the standard answer                                                             | Low                             |
| **DPO** (Direct Preference Optimization)              | Same prompt with a "better answer" and a "worse answer"          | Prefer the better answer _relative_ to the worse one — learns relative preference, not a single gold answer | Medium                          |
| **RLHF** (Reinforcement Learning from Human Feedback) | Human preference data → reward model → RL optimization           | Generate responses that better match human preferences                                                      | High (extra reward-model stage) |

By **parameter update strategy**, fine-tuning splits into:

- **Full-parameter fine-tuning**: updates every parameter in the model. Maximum training freedom, maximum resource consumption.
- **Parameter-Efficient Fine-Tuning (PEFT)**: updates only a small number of parameters or introduces small trainable modules. Dramatically lower resource usage while still adapting effectively — common methods include **LoRA** and **QLoRA**.

<a name="model-validation"></a>

### Model Validation

After fine-tuning, you must verify the model actually learned the target capability. Validation should not stop at "training loss went down" — combine validation-set metrics, sample inference results, and real task performance to judge generalization, stability, and usability.

Validation surfaces problems like overfitting, weak instruction-following, and unstable answer quality — and provides the evidence for subsequent data optimization, hyperparameter adjustment, and training-strategy improvements.

<a name="hands-on-sft-qwen3-06b-from-scratch"></a>

## Hands-On: SFT Qwen3-0.6B from Scratch

Now let's walk through a concrete SFT implementation. The goal: fine-tune **Qwen3-0.6B-Base** into a model that follows human instructions and holds a multi-turn conversation.

<a name="setup-model-and-data"></a>

### Setup: Model and Data

The training data is the [HuggingFaceH4/ultrachat_200k](https://huggingface.co/datasets/HuggingFaceH4/ultrachat_200k) dataset, downloadable from the ModelScope community:

```bash
uv pip install modelscope
modelscope download --dataset HuggingFaceH4/ultrachat_200k \
  --local_dir ./data/ultrachat_200k
```

The pre-trained model is `Qwen/Qwen3-0.6B-Base`, also from ModelScope:

```bash
modelscope download --model Qwen/Qwen3-0.6B-Base \
  --local_dir ./model/Qwen3-0.6B-Base
```

<a name="step-1-chat-template"></a>

### Step 1: Chat Template

When open-source LLM vendors train instruction/dialogue models, they define a fixed **chat template** that converts a multi-turn message sequence into the exact text format the model sees.

The tokenizer ships with this template. It turns a conversation expressed as a list of messages into a single string that matches the model's training format:

```
[{"role": "system",    "content": "You are a helpful assistant."},
 {"role": "user",      "content": "What is SFT?"},
 {"role": "assistant", "content": "SFT stands for ..."}]

              │  tokenizer.apply_chat_template(...)
              ▼

<|im_start|>system
You are a helpful assistant.<|im_end|>
<|im_start|>user
What is SFT?<|im_end|>
<|im_start|>assistant
SFT stands for ...<|im_end|>
```

![chat-training](2-2-3.png)
At training time, you can see below process:
![training](2-2-6.png)

At inference time, the **same chat template** must wrap the input: the multi-turn history is organized into a token sequence in the prescribed format, so the LLM can keep doing Next Token Prediction from the context and generate a reply — which is how multi-turn dialogue works.
![inference-training](2-2-5.png)

Here is the data-processing function:

```python
def get_data_ultrachat_200k(config: SFTConfig, tokenizer) -> List[Dict]:
    import datasets

    ultrachat_200k_data: datasets.DatasetDict = datasets.load_dataset("./data/ultrachat_200k")

    train_data = []
    i = 0

    while True:
        data: List = ultrachat_200k_data["train_sft"][i]["messages"]

        # prepend a system prompt
        data.insert(0, {"role": "system", "content": "You are a helpful assistant."})

        input_ids = tokenizer.apply_chat_template(
            data,
            tokenize=True,
            add_generation_prompt=False,
            truncation=True,
            max_length=2500,
        )

        train_data.append({"input_ids": input_ids})

        i += 1
        if i % 1000 == 0:
            print(f"processed {i} samples")
        # only train on train_data_size samples
        if i == config.train_data_size:
            break

    return train_data
```

<a name="step-2-answer-mask"></a>

### Step 2: Answer Mask

In the SFT stage, we want the model to answer **given** the user's question (or the multi-turn history). So we should **not** compute loss on the user-prompt tokens — only on the assistant's answer tokens. **This is the most essential difference between SFT and pre-training.**

After the chat template turns data into token sequences, we build a mask that marks the assistant-answer positions; loss is computed only there:

```
<|im_start|>user  What is SFT?<|im_end|>  <|im_start|>assistant  SFT stands for...<|im_end|>
└──────────────── mask = 0 (no loss) ────────────────┘└────────── mask = 1 (loss) ──────────┘
```

![answer-mask](2-2-4.png)
The mask is built by locating every assistant span — from the tokens after `<|im_start|>assistant\n` up to and including `<|im_end|>`:

```python
def create_answer_mask(input_ids: torch.Tensor, tokenizer) -> torch.Tensor:
    """
    Build a 0/1 mask: 1 only on assistant-answer tokens.
    input_ids: [batch_size, seq_len]
    returns:   [batch_size, seq_len]
    """
    # token ids of the assistant-turn delimiters
    assistant_header_ids = tokenizer.encode("<|im_start|>assistant\n", add_special_tokens=False)
    im_end_id = tokenizer.encode("<|im_end|>", add_special_tokens=False)[0]
    header_len = len(assistant_header_ids)

    mask = torch.zeros_like(input_ids)
    batch_size, seq_len = input_ids.shape

    for b in range(batch_size):
        ids = input_ids[b].tolist()
        i = 0
        while i <= seq_len - header_len:
            # found an assistant header -> mask the answer body until <|im_end|>
            if ids[i:i + header_len] == assistant_header_ids:
                j = i + header_len
                while j < seq_len and ids[j] != im_end_id:
                    mask[b, j] = 1
                    j += 1
                i = j
            i += 1

    return mask
```

<a name="step-3-loss-function"></a>

### Step 3: Loss Function

The essence of supervised fine-tuning: **given a specific prompt as input, make the model's output as close as possible to the training data's answer.**

![loss-essence](2-2-7.png)
Formally, the goal is to maximize the probability that the model produces the target answer given the question. Since an answer is a sequence of tokens, that probability factorizes into a product of per-step conditional probabilities (the maximum-likelihood idea):

```
P(Answer | Question) = P(y₁ | Question) · P(y₂ | Question, y₁) · … · P(yₙ | Question, y₁…yₙ₋₁)
```

![loss](2-2-8.png)
The SFT training objective is to maximize this product. But there's an engineering catch. Each conditional probability is a number between 0 and 1, and multiplying many numbers below 1 shrinks the result exponentially:

- With an average per-step probability of 0.05, after 20 tokens you get 0.05²⁰ ≈ 9.5 × 10⁻²⁷;
- A normal sentence of tens or hundreds of tokens drives the product below the minimum precision of floating-point numbers — it becomes 0. This is **numerical underflow**.

So the conclusion is clear: mathematically it's a product, but **engineering code never multiplies probabilities directly**. Instead, use the logarithm property `log(a · b) = log a + log b` to turn multiplication into addition, add a negative sign to convert the maximization into the minimization that loss functions use, and divide by the total number of (masked) tokens to get an average loss:

```
Loss = − (1/N) · Σᵢ log P(yᵢ | Question, y₁…yᵢ₋₁)      (summed over assistant tokens only)
```

![loss](2-2-9.png)
Implementation:

```python
def compute_loss(output_logits, target_labels, answer_mask):
    """
    Compute the (masked, averaged) negative log-likelihood loss.
    """
    # 1. log-softmax over the vocabulary dimension
    log_probs = torch.nn.functional.log_softmax(output_logits, dim=-1)

    # 2. gather the log-prob of each target label
    target_probs = torch.gather(
        log_probs,
        dim=-1,
        index=target_labels.unsqueeze(-1)
    )

    # 3. negate to get negative log-likelihood
    negative_target_probs = -target_probs
    negative_target_probs = negative_target_probs.squeeze(-1)

    # 4. apply the answer mask: only assistant tokens contribute
    losses = torch.mul(negative_target_probs, answer_mask)

    # 5. count the real (answer) tokens
    total_tokens_num = answer_mask.sum()

    # average loss: batches without any assistant answer are filtered out
    # beforehand, so total_tokens_num is guaranteed > 0
    avg_loss = losses.sum() / total_tokens_num

    return avg_loss
```

<a name="step-4-training-loop"></a>

### Step 4: Training Loop

With the loss function in place, we can write the main training logic. The overall flow is similar to traditional NLP tasks:

1. **Tensor preparation**: iterate the data, pad `input_ids`, build inputs and labels;
2. **Forward pass**: run the model to get the LM-head logits;
3. **Loss computation**: apply the loss function to logits and labels for the current batch;
4. **Backward pass**: compute gradients;
5. **Parameter update**: update parameters with an optimizer (e.g., AdamW).

```python
def train(model, tokenizer, config: SFTConfig):
    """
    Training script
    """
    device = config.device
    model.to(device)
    model.train()
    train_data = get_data_ultrachat_200k(config, tokenizer=tokenizer)

    # number of steps
    num_steps = len(train_data) // config.batch_size \
        if len(train_data) % config.batch_size == 0 \
        else len(train_data) // config.batch_size + 1

    # optimizer
    optimizer = torch.optim.AdamW(model.parameters(), lr=config.max_learning_rate)

    # tensorboard writer
    writer = SummaryWriter(config.log_dir)

    import tqdm
    progress_bar = tqdm.tqdm(total=num_steps)
    train_step_losses = []
    pad_token_id = tokenizer.pad_token_id

    for step in range(num_steps):
        # 1. get the current batch and pad sequences to the batch max length
        batch_data = train_data[step * config.batch_size:(step + 1) * config.batch_size]
        max_len = max([len(seqs["input_ids"]) for seqs in batch_data])
        padded_data = []
        for ids in batch_data:
            padding_length = max_len - len(ids["input_ids"])
            padded_sequence = torch.nn.functional.pad(
                torch.tensor(ids["input_ids"], dtype=torch.long),
                (0, padding_length),
                value=pad_token_id,
            ).tolist()
            padded_data.append(padded_sequence)

        # 2. convert to a tensor
        padded_data = torch.tensor(padded_data, dtype=torch.long).to(device)

        # 3. shifted input/target pairs for next-token prediction
        input_ids = padded_data[:, :-1]
        target_labels = padded_data[:, 1:]

        # 4. masks: exclude padding tokens AND non-answer tokens
        padding_mask = torch.where(input_ids == pad_token_id, 0, 1)
        answer_mask = create_answer_mask(input_ids, tokenizer)
        final_loss_mask = padding_mask & answer_mask

        # 5. forward pass
        output_logits = model(input_ids).logits

        # 6. loss
        loss = compute_loss(output_logits, target_labels, final_loss_mask)

        # 7. backward pass
        loss.backward()
        progress_bar.update(1)
        progress_bar.set_postfix({"loss": loss.item()})
        train_step_losses.append(loss.item())

        # 8. cosine learning-rate schedule with warmup
        current_learning_rate = cosine_decay(
            current_step=step,
            warmup_ratio=config.warmup_ratio,
            min_learning_rate=config.min_learing_rate,
            max_learning_rate=config.max_learning_rate,
            total_steps=num_steps,
        )
        writer.add_scalar("learning_rate", current_learning_rate, step)
        for param_group in optimizer.param_groups:
            param_group["lr"] = current_learning_rate

        optimizer.step()
        optimizer.zero_grad()

        # log the recent average loss
        should_log = step % config.log_iter == 0 or step == num_steps - 1
        if should_log:
            average_loss = train_step_losses[-config.log_iter:]
            writer.add_scalar("train_loss", np.mean(average_loss), step)
```

<a name="step-5-inference-verification"></a>

### Step 5: Inference Verification

Use `model.generate()` to test the fine-tuned model:

```python
from transformers import AutoModelForCausalLM, AutoTokenizer
from argparse import ArgumentParser

parser = ArgumentParser()
parser.add_argument("--prompt", type=str)
parser.add_argument("--model_path", type=str)
args = parser.parse_args()

# 1. load model and tokenizer
model = AutoModelForCausalLM.from_pretrained(args.model_path)
tokenizer = AutoTokenizer.from_pretrained(args.model_path)

model.eval()
model.to("cuda")

# 2. tokenize the prompt
prompt = args.prompt
# Why add_generation_prompt=True? Because our mask excluded the three tokens
# "<|im_start|>assistant\n" from the loss. The model never learned to *produce*
# them — it learned to answer *following* them. So at inference we must append
# them ourselves as the generation cue.
message_list = [
    {"role": "system", "content": "你是一个专业的助手"},
    {"role": "user", "content": prompt},
]
inputs = tokenizer.apply_chat_template(
    message_list,
    tokenize=True,
    add_generation_prompt=True,
    return_tensors="pt",
)

# 3. autoregressive generation
input_ids = inputs["input_ids"].to("cuda")
attention_mask = inputs["attention_mask"].to("cuda")
output_ids = model.generate(
    input_ids=input_ids,
    attention_mask=attention_mask,
    eos_token_id=[151643, 151645],
    max_new_tokens=128,
)
res_token_ids = output_ids[0][len(input_ids[0]):]
print(tokenizer.decode(res_token_ids))
```

<a name="pitfalls-overfitting-and-catastrophic-forgetting"></a>

## Pitfalls: Overfitting and Catastrophic Forgetting

With SFT, if you train too many epochs, use too high a learning rate, or train on a small dataset with a narrow distribution, the model may **overfit** the fine-tuning data: it performs well on training-related tasks but degrades on general knowledge, general instruction-following, or out-of-distribution questions. In part this manifests as **catastrophic forgetting** — the model's original general capabilities get overwritten or weakened by the new task data.

Mitigations:

| Strategy                           | How to apply                                                                                                                                                   |
| ---------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **Control epochs & learning rate** | Use early stopping based on validation-set performance. For small datasets, start with 1–2 epochs, then adjust based on validation and real results            |
| **Mix in general data**            | Alongside task data, include some high-quality general instruction/answer data to reduce the model's drift toward a single task                                |
| **Dual evaluation sets**           | Maintain both a task-capability and a general-capability benchmark; evaluate both after fine-tuning so you don't sacrifice base abilities for task performance |

<a name="faq"></a>

## FAQ

**Q1: Should I fine-tune a Base model or an Instruct model?**

For most applications, start with the Instruct model. It already understands instructions and converses well, so you need less data and less training effort. Choose a Base model only for highly customized scenarios — an unusual task format, or a large volume of high-quality domain data with deep adaptation goals.

**Q2: I only have a few hundred labeled examples. Is fine-tuning worth it?**

Try Prompt Engineering and RAG first — they are cheaper and often sufficient. If you do fine-tune with very little data (< 300 examples), use an Instruct model, keep epochs to 1–2, and mix in general instruction data to avoid catastrophic forgetting.

**Q3: What is the essential difference between SFT and pre-training?**

The loss mask. Pre-training computes loss on all tokens; SFT computes loss **only on the assistant's answer tokens**. The model learns to answer given a prompt, not to reproduce the prompt.

**Q4: Why not multiply token probabilities directly in the loss?**

Numerical underflow. Per-token probabilities are below 1, and a product of dozens of them collapses below floating-point precision to 0. Taking the log turns the product into a sum, and negating turns maximization into minimization.

**Q5: Why does inference need `add_generation_prompt=True`?**

Because the answer mask excluded the `<|im_start|>assistant\n` header tokens from the loss — the model never learned to generate them, only to continue after them. Inference must append that header as the cue to start answering.

**Q6: SFT, DPO, or RLHF — which one do I need?**

SFT if you have labeled instruction→answer pairs and want the model to imitate a standard answer. DPO if you have preference pairs (better vs. worse answers for the same prompt) and want relative-preference learning at moderate cost. RLHF if you need the strongest behavior alignment and can afford the extra reward-model training stage and pipeline complexity.

**Q7: How big should the model be?**

Not "as big as possible." Match size to task complexity, hardware, latency, and deployment cost. A 7B/8B or 14B Instruct model is a solid baseline for most business projects; scale to 32B+ only when evaluation shows deficits in complex reasoning, long context, or structured-output stability.

<a name="summary"></a>

## Summary

- **Fine-tuning adapts a general LLM to a specific task, style, domain, or preference** — but try Prompt Engineering and RAG first, and prefer Instruct models as the starting point.
- **The workflow is four stages**: Model Selection → Data Preparation → Training → Validation. Model choice trades capability against cost; data quality decides the ceiling of model performance.
- **Training methods differ by objective** (SFT imitates standard answers, DPO learns relative preferences, RLHF aligns via a reward model) **and by update strategy** (full-parameter vs. PEFT like LoRA/QLoRA).
- **The SFT implementation reduces to a few core ideas**: the chat template converts dialogue to tokens; the answer mask restricts loss to assistant tokens — the essential difference from pre-training; the loss is an averaged negative log-likelihood (log-sum, never probability product, to avoid underflow); the training loop is standard padding → forward → loss → backward → optimizer step; and inference must re-add the generation prompt.
- **Watch for overfitting and catastrophic forgetting**: control epochs and learning rate, mix in general data, and evaluate task and general capabilities side by side.
