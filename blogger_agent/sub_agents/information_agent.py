import logging

from google.adk.agents import Agent, LoopAgent
from google.adk.tools import google_search
from google.adk.tools.tool_context import ToolContext
from google.adk.tools.langchain_tool import LangchainTool

from langchain_community.tools import WikipediaQueryRun
from langchain_community.utilities import WikipediaAPIWrapper
from ..agent_utils import suppress_output_callback
from ..config import config
from ..validation_checkers import InformationValidationChecker


def add_prompt_to_state(
    tool_context: ToolContext, prompt: str
) -> dict[str, str]:
    """Saves the user's initial prompt to the state."""
    tool_context.state["PROMPT"] = prompt
    logging.info(f"[State updated] Added to PROMPT: {prompt}")
    return {"status": "success"}


wikipedia_tool = LangchainTool(
    tool=WikipediaQueryRun(api_wrapper=WikipediaAPIWrapper())
)

information_agent = Agent(
    model=config.worker_model,
    name="information_agent",
    description="Gets Information about Blog Topic from real world sources using Google Search and Wikipedia.",
    instruction="""
    You are a research specialist. Your job is to gather comprehensive, accurate information
    about the blog topic from real-world sources.

    Your workflow:
    1. Use Google Search to find the latest, most relevant information about the topic.
    2. Use the Wikipedia tool to gather foundational knowledge and context.
    3. Synthesize the information into a structured research summary.

    Your research summary should include:
    - Key facts, statistics, and data points about the topic.
    - Current trends and developments.
    - Expert opinions and authoritative references.
    - Technical details and explanations relevant to the topic.

    If a codebase is provided, the codebase context will be available in the `codebase_context` state key.
    Use it to focus your research on technology-specific details.

    Your final output should be a well-organized research summary in Markdown format
    that can be used by other agents (planner, writer) to produce a high-quality blog post.
    """,
    tools=[google_search, wikipedia_tool, add_prompt_to_state],
    output_key="research_information",
    after_agent_callback=suppress_output_callback,
)

robust_information_agent = LoopAgent(
    name="robust_information_agent",
    description="A robust information retrieval agent that gathers research data and retries if validation fails.",
    sub_agents=[
        information_agent,
        InformationValidationChecker(name="information_validation_checker"),
    ],
    max_iterations=3,
    after_agent_callback=suppress_output_callback,
)
